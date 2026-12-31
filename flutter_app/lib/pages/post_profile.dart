part of '../main.dart';

class PostPage extends StatefulWidget {
  final Post post;
  const PostPage(this.post, {super.key});
  @override
  State<PostPage> createState() => _PostPageState();
}

class _PostPageState extends State<PostPage> {
  Map<String, dynamic>? _detail;
  Object? _error;
  bool _hotSort = true;
  List<Map<String, String>> _comments = [];
  int _commentPage = 1;
  bool _hasMoreComments = false;
  bool _loadingMore = false;
  final Map<String, List<Map<String, String>>> _subReplies = {};
  final Set<String> _expanded = {};
  final Set<String> _liked = {};
  final _replyCtrl = TextEditingController();
  final _replyFocus = FocusNode();
  Map<String, String>? _replyTarget;
  bool _sending = false;
  bool _postLiked = false;
  bool _liking = false;
  String _pulsePid = '';
  Timer? _pulseTimer;
  String _fid = '';
  String _topicId = '';
  // 回复栏上滑隐藏、停下显现（与悬浮底栏同一套逻辑）
  final _barVisible = ValueNotifier<bool>(true);
  Timer? _barTimer;
  final _postScroll = ScrollController();
  final _commentsKey = GlobalKey();

  bool get _barPinned =>
      _replyFocus.hasFocus ||
      _replyCtrl.text.trim().isNotEmpty ||
      _replyTarget != null;

  void _showBar() {
    _barTimer?.cancel();
    _barVisible.value = true;
  }

  @override
  void initState() {
    super.initState();
    recordHistory(widget.post);
    _replyFocus.addListener(() {
      if (_replyFocus.hasFocus) _showBar();
    });
    _load();
  }

  @override
  void dispose() {
    _barTimer?.cancel();
    _pulseTimer?.cancel();
    _barVisible.dispose();
    _postScroll.dispose();
    _replyFocus.dispose();
    _replyCtrl.dispose();
    super.dispose();
  }

  /// 评论数按钮：跳转到评论区（不是聚焦回复框）。
  /// 评论区标题在长列表里可能还没建出来（懒构建），先回顶部再
  /// 快速向下滚动寻找锚点，找到后精确对齐到「全部评论」。
  Future<void> _jumpToComments() async {
    _showBar();
    _replyFocus.unfocus();
    bool align(bool animate) {
      final ctx = _commentsKey.currentContext;
      if (ctx == null) return false;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0,
        duration: animate ? const Duration(milliseconds: 350) : Duration.zero,
        curve: Curves.easeOutCubic,
      );
      return true;
    }

    if (align(true) || !_postScroll.hasClients) return;
    _postScroll.jumpTo(0);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || align(true)) return;
    final max = _postScroll.position.maxScrollExtent;
    if (max <= 0) return;
    unawaited(
      _postScroll.animateTo(
        max,
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeInOutCubic,
      ),
    );
    for (var n = 0; n < 80; n++) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (!mounted) return;
      if (_commentsKey.currentContext != null) {
        _postScroll.jumpTo(_postScroll.offset);
        align(true);
        _showBar();
        return;
      }
      if (_postScroll.offset >= _postScroll.position.maxScrollExtent - 1) {
        break;
      }
    }
    _showBar();
  }

  Future<void> _togglePostLike() async {
    if (_liking) return;
    if (!guardWebWriteUi(context)) return;
    if (!ExtraApi.loggedIn) {
      snack(context, '请先登录');
      return;
    }
    setState(() => _liking = true);
    if (!await ensureRiskCookie()) {
      if (mounted) {
        setState(() => _liking = false);
        snack(context, kRiskCookieGuide);
      }
      return;
    }
    try {
      await ExtraApi.recommendThread(widget.post.tid, _fid, !_postLiked);
      if (!mounted) return;
      setState(() {
        _postLiked = !_postLiked;
        _liking = false;
      });
      snack(context, _postLiked ? '已点赞' : '已取消点赞');
    } catch (e) {
      if (mounted) {
        setState(() => _liking = false);
        snack(context, '点赞失败：${friendlyError(e)}');
      }
    }
  }

  Future<void> _sharePost() async {
    final title =
        s(_detail?['title']).isEmpty ? widget.post.title : s(_detail?['title']);
    await Clipboard.setData(
      ClipboardData(
        text: '$title\nhttps://bbs.hupu.com/${widget.post.tid}.html',
      ),
    );
    if (mounted) snack(context, '链接已复制，可粘贴分享');
  }

  Future<void> _load() async {
    try {
      final d = await HupuApi.postDetail(widget.post.tid);
      if (!mounted) return;
      if (s(d['title']).isEmpty &&
          s(d['content']).isEmpty &&
          (d['images'] as List).isEmpty) {
        // 详情兜底：解析全空不显示空白页，给错误重试
        setState(() => _error = Exception('该内容暂时无法打开，请重试'));
        return;
      }
      final seen = <String>{};
      final comments = <Map<String, String>>[
        ...(d['light'] as List).cast<Map<String, String>>(),
        ...(d['replies'] as List).cast<Map<String, String>>(),
      ].where((c) => seen.add(c['pid'] ?? '')).toList();
      setState(() {
        _detail = d;
        _comments = comments;
        _applyLocalLights(comments);
        _commentPage = 1;
        _hasMoreComments = comments.length >= 10;
      });
      for (final img in (d['images'] as List).take(10)) {
        precacheImage(NetImageProvider(img as String), context)
            .catchError((_) {});
      }
      // 桌面版 meta（fid/topicId）供回复/点亮
      final (fid, topicId) = await ExtraApi.postMeta(widget.post.tid);
      if (mounted) {
        setState(() {
          _fid = fid;
          _topicId = topicId;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _loadMoreComments() async {
    if (_loadingMore || !_hasMoreComments) return;
    setState(() => _loadingMore = true);
    try {
      final (page, hasMore) = await ExtraApi.replyList(
        widget.post.tid,
        page: _commentPage + 1,
      );
      if (!mounted) return;
      final seen = _comments.map((c) => c['pid']).toSet();
      final more = page.where((c) => seen.add(c['pid'])).toList();
      _applyLocalLights(more);
      setState(() {
        _comments = [..._comments, ...more];
        _hasMoreComments = hasMore && more.isNotEmpty;
        _commentPage++;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingMore = false;
          _hasMoreComments = false;
        });
      }
    }
  }

  Future<void> _toggleSub(Map<String, String> comment) async {
    final pid = comment['pid'] ?? '';
    if (pid.isEmpty) return;
    if (_expanded.contains(pid)) {
      setState(() => _expanded.remove(pid));
      return;
    }
    setState(() => _expanded.add(pid));
    if (_subReplies.containsKey(pid)) return;
    try {
      final subs = await ExtraApi.subReplies(widget.post.tid, pid);
      if (mounted) setState(() => _subReplies[pid] = subs);
    } catch (_) {
      if (mounted) setState(() => _subReplies[pid] = []);
    }
  }

  // 点亮已放弃服务器提交（用户决定）：纯本地变红动画+计数+持久化，
  // 不发写请求、不打开 WebView、无遮罩无等待。
  Map<String, dynamic> get _localLights {
    final v = Store.data['localLights'];
    if (v is Map) return v.cast<String, dynamic>();
    final m = <String, dynamic>{};
    Store.data['localLights'] = m;
    return m;
  }

  // 刷新/分页加载后把本地点亮状态叠加到服务器数据上
  void _applyLocalLights(List<Map<String, String>> comments) {
    final local = _localLights;
    for (final c in comments) {
      final pid = c['pid'] ?? '';
      if (pid.isEmpty) continue;
      final serverOn = c['hasLight'] == '1';
      final localOn = local.containsKey(pid) ? local[pid] == '1' : serverOn;
      if (localOn != serverOn) {
        c['lights'] = '${i(c['lights']) + (localOn ? 1 : -1)}';
      }
      c['hasLight'] = localOn ? '1' : '';
      if (localOn) {
        _liked.add(pid);
      } else {
        _liked.remove(pid);
      }
    }
  }

  void _toggleLike(Map<String, String> comment) {
    final pid = comment['pid'] ?? '';
    if (pid.isEmpty) return;
    final on = !_liked.contains(pid);
    setState(() {
      if (on) {
        _liked.add(pid);
        comment['hasLight'] = '1';
      } else {
        _liked.remove(pid);
        comment['hasLight'] = '';
      }
      final n = i(comment['lights']) + (on ? 1 : -1);
      comment['lights'] = '${n < 0 ? 0 : n}';
      _pulsePid = pid;
    });
    final local = _localLights;
    local.remove(pid);
    local[pid] = on ? '1' : '0';
    while (local.length > 2000) {
      local.remove(local.keys.first);
    }
    Store.save();
    _pulseTimer?.cancel();
    _pulseTimer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _pulsePid = '');
    });
  }

  Future<void> _sendReply() async {
    final content = _replyCtrl.text.trim();
    if (content.isEmpty || _sending) return;
    if (!guardWebWriteUi(context)) return;
    if (!ExtraApi.loggedIn) {
      snack(context, '请先登录');
      return;
    }
    setState(() => _sending = true);
    final signature = s(Store.data['signature']);
    final full = signature.isEmpty ? content : '$content\n$signature';
    try {
      await ExtraApi.createReply(
        widget.post.tid,
        _fid,
        _topicId,
        _replyTarget?['pid'] ?? '0',
        full,
      );
      if (!mounted) return;
      _replyCtrl.clear();
      setState(() {
        _replyTarget = null;
        _sending = false;
      });
      snack(context, '回复已发布');
      // 合并新楼层，不丢已加载分页
      final d = await HupuApi.postDetail(widget.post.tid);
      if (!mounted) return;
      final seen = _comments.map((c) => c['pid']).toSet();
      final fresh = <Map<String, String>>[
        ...(d['light'] as List).cast<Map<String, String>>(),
        ...(d['replies'] as List).cast<Map<String, String>>(),
      ].where((c) => seen.add(c['pid'])).toList();
      setState(() {
        _detail = d;
        _comments = [..._comments, ...fresh];
      });
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        snack(context, '回复失败，草稿已保留：${friendlyError(e)}');
      }
    }
  }

  bool get _faved => (Store.data['favorites'] as List? ?? []).any(
        (e) => s(m(e)['tid']) == widget.post.tid,
      );

  void _toggleFav() {
    final list = List.of(Store.data['favorites'] as List? ?? []);
    if (_faved) {
      list.removeWhere((e) => s(m(e)['tid']) == widget.post.tid);
    } else {
      list.add({
        'tid': widget.post.tid,
        'title': widget.post.title,
        'img': widget.post.img,
        'group': '未分组',
      });
    }
    Store.data['favorites'] = list;
    Store.save();
    setState(() {});
  }

  Widget _commentCard(Map<String, String> c, {bool sub = false}) {
    final pid = c['pid'] ?? '';
    final replyCount = i(c['replies']);
    final expanded = _expanded.contains(pid);
    final subs = _subReplies[pid] ?? [];
    return PrismCard(
      margin: sub
          ? const EdgeInsets.fromLTRB(44, 2, 12, 2)
          : const EdgeInsets.fromLTRB(12, 4, 12, 4),
      color: sub
          ? Theme.of(context)
              .colorScheme
              .surfaceContainerHighest
              .withValues(alpha: .45)
          : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: (c['uid'] ?? '').isEmpty
                      ? null
                      : () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => UserPage(
                                c['uid']!,
                                name: c['user']!,
                                avatar: c['avatar']!,
                              ),
                            ),
                          ),
                  child: Row(
                    children: [
                      PrismAvatar(
                        radius: 14,
                        backgroundImage: (c['avatar'] ?? '').isEmpty
                            ? null
                            : NetImageProvider(c['avatar']!),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        c['user'] ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (c['isAuthor'] == '1') ...[
                        const SizedBox(width: 6),
                        officialBadge('楼主'),
                      ],
                    ],
                  ),
                ),
                const Spacer(),
                Text(
                  c['time'] ?? '',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF868D96),
                  ),
                ),
              ],
            ),
            if ((c['quoteContent'] ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHighest
                      .withValues(alpha: .6),
                  borderRadius: BorderRadius.circular(6),
                  border: const Border(
                    left: BorderSide(color: Color(kRed), width: 3),
                  ),
                ),
                child: Text(
                  '${(c['quoteUser'] ?? '').isEmpty ? '' : '@${c['quoteUser']}：'}${c['quoteContent']}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF868D96),
                    height: 1.45,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            if ((c['content'] ?? '').isNotEmpty)
              richText(
                c['content'] ?? '',
                const TextStyle(fontSize: 15, height: 1.55),
              ),
            if ((c['images'] ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final img in (c['images'] ?? '')
                        .split('|')
                        .where((x) => x.isNotEmpty))
                      GestureDetector(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => ImagePage(img)),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: netImg(img, w: 120, h: 120),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                PrismInkWell(
                  onTap: () => _toggleLike(c),
                  child: AnimatedScale(
                    scale: _pulsePid == pid ? 1.35 : 1.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    child: Row(
                    children: [
                      Icon(
                        _liked.contains(pid)
                            ? Icons.thumb_up
                            : Icons.thumb_up_outlined,
                        size: 15,
                        color: _liked.contains(pid)
                            ? const Color(kRed)
                            : const Color(0xFF868D96),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '亮了 ${c['lights'] ?? '0'}',
                        style: TextStyle(
                          fontSize: 12,
                          color: _liked.contains(pid)
                              ? const Color(kRed)
                              : const Color(0xFF868D96),
                        ),
                      ),
                    ],
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                PrismInkWell(
                  onTap: () {
                    setState(() => _replyTarget = c);
                    _showBar();
                    _replyFocus.requestFocus();
                  },
                  child: const Row(
                    children: [
                      Icon(
                        Icons.mode_comment_outlined,
                        size: 15,
                        color: Color(0xFF868D96),
                      ),
                      SizedBox(width: 4),
                      Text(
                        '回复',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF868D96),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!sub && replyCount > 0) ...[
                  const SizedBox(width: 18),
                  PrismInkWell(
                    onTap: () => _toggleSub(c),
                    child: Row(
                      children: [
                        Text(
                          expanded ? '收起回复' : '展开 $replyCount 条回复',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(kRed),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Icon(
                          expanded ? Icons.expand_less : Icons.expand_more,
                          size: 15,
                          color: const Color(kRed),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            if (!sub && expanded) ...[
              const SizedBox(height: 8),
              if (!_subReplies.containsKey(pid))
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(8),
                    child: PrismProgress(),
                  ),
                )
              else if (subs.isEmpty)
                const Text(
                  '暂无楼中楼回复',
                  style: TextStyle(fontSize: 12, color: Color(0xFF868D96)),
                )
              else
                ...subs.map((x) => _commentCard(x, sub: true)),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    var replies = [..._comments];
    if (_hotSort) {
      replies.sort((a, b) => i(b['lights']).compareTo(i(a['lights'])));
    } else {
      replies = replies.reversed.toList();
    }
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(context, '帖子'),
        extendBody: true,
        body: wideCenter(
            d == null
                ? (_error != null ? errorRetry(_error!, _load) : skeletonList())
                : PrismRefresh(
                    onRefresh: _load,
                    color: const Color(kRed),
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (n.metrics.pixels >
                            n.metrics.maxScrollExtent - 600) {
                          _loadMoreComments();
                        }
                        // 回复栏上滑隐藏、下滑恢复，滑动停下再次出现；
                        // 输入中/已输入/回复某楼时钉住不藏。
                        if (n.metrics.axis == Axis.vertical) {
                          if (n is UserScrollNotification) {
                            if (n.direction == ScrollDirection.reverse &&
                                !_barPinned) {
                              _barVisible.value = false;
                            } else if (n.direction == ScrollDirection.forward) {
                              _barVisible.value = true;
                            }
                          }
                          _barTimer?.cancel();
                          _barTimer = Timer(
                            const Duration(milliseconds: 800),
                            () => _barVisible.value = true,
                          );
                        }
                        return false;
                      },
                      child: ListView(
                        controller: _postScroll,
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        padding: const EdgeInsets.only(bottom: 112),
                        children: [
                          PrismCard(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s(d['title']).isEmpty
                                        ? widget.post.title
                                        : s(d['title']),
                                    style: const TextStyle(
                                      fontSize: 20,
                                      height: 1.35,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      GestureDetector(
                                        onTap: s(d['authorUid']).isEmpty
                                            ? null
                                            : () => Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) => UserPage(
                                                      s(d['authorUid']),
                                                      name: s(d['author']),
                                                      avatar: s(d['avatar']),
                                                    ),
                                                  ),
                                                ),
                                        child: Row(
                                          children: [
                                            PrismAvatar(
                                              radius: 16,
                                              backgroundColor:
                                                  const Color(0xFFEA0E20),
                                              backgroundImage:
                                                  s(d['avatar']).isEmpty
                                                      ? null
                                                      : NetImageProvider(
                                                          s(d['avatar'])),
                                              // 头像实在取不到显示昵称首字，永不空白
                                              child: s(d['avatar']).isEmpty
                                                  ? Text(
                                                      s(d['author']).isEmpty
                                                          ? '虎'
                                                          : s(d['author'])
                                                              .characters
                                                              .first,
                                                      style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 13,
                                                          fontWeight:
                                                              FontWeight.w700),
                                                    )
                                                  : null,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              s(d['author']),
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        s(d['time']),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF868D96),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  richText(
                                    s(d['content']),
                                    const TextStyle(
                                      fontSize: 16,
                                      height: 1.55,
                                    ),
                                  ),
                                  for (final img in (d['images'] as List))
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: GestureDetector(
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                ImagePage(img as String),
                                          ),
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          child: netImg(img as String),
                                        ),
                                      ),
                                    ),
                                  for (final link in (d['links'] as List))
                                    Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: PrismCard(
                                        margin: EdgeInsets.zero,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest,
                                        child: PrismListTile(
                                          leading: const Icon(Icons.link),
                                          title: Text(
                                            link as String,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          subtitle: Text(
                                            Uri.tryParse(link)?.host ?? '',
                                          ),
                                          onTap: () async {
                                            await Clipboard.setData(
                                              ClipboardData(text: link),
                                            );
                                            if (context.mounted) {
                                              snack(context, '链接已复制');
                                            }
                                          },
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            key: _commentsKey,
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                            child: Row(
                              children: [
                                const Text(
                                  '全部评论',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                                const Spacer(),
                                SegmentedButton<bool>(
                                  segments: const [
                                    ButtonSegment(
                                        value: true, label: Text('最热')),
                                    ButtonSegment(
                                        value: false, label: Text('最新')),
                                  ],
                                  selected: {_hotSort},
                                  onSelectionChanged: (v) =>
                                      setState(() => _hotSort = v.first),
                                ),
                              ],
                            ),
                          ),
                          ...replies.map((c) => _commentCard(c)),
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: Center(
                              child: _loadingMore
                                  ? const PrismProgress()
                                  : Text(_hasMoreComments
                                      ? '上滑加载更多评论'
                                      : '没有更多评论了'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            maxWidth: 980),
        // 评论栏随输入法抬高：bottomNavigationBar 默认不随键盘上移，
        // 被输入法挡住看不到输入内容。按 viewInsets 底部垫高贴键盘上方。
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: _replyBar(),
        ),
      ),
    );
  }

  Widget _barAction(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool active = false,
  }) {
    final color =
        active ? const Color(kRed) : Theme.of(context).colorScheme.onSurface;
    return PrismInkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 23, color: color),
            const SizedBox(height: 1),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.1,
                color: color,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 悬浮玻璃回复栏：与悬浮底栏同款磨砂/液态玻璃（跟随设置），
  /// 写评胶囊 + 评论/点赞/收藏/分享，上滑隐藏、停下显现。
  Widget _replyBar() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<bool>(
      valueListenable: _barVisible,
      builder: (_, visible, child) => AnimatedScale(
        // MD Glass：下滑收缩为小胶囊（不消失），上滑展开
        scale: visible ? 1 : 0.62,
        alignment: Alignment.bottomCenter,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0.92,
          duration: const Duration(milliseconds: 240),
          child: child,
        ),
      ),
      child: ValueListenableBuilder<String>(
        valueListenable: bottomStyle,
        builder: (_, style, __) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: style == 'liquid' ? 28 : 18,
                  sigmaY: style == 'liquid' ? 28 : 18,
                ),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                  decoration: BoxDecoration(
                    color: style == 'liquid'
                        ? null
                        : (dark ? Colors.black : Colors.white).withValues(
                            alpha: 0.82,
                          ),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: style == 'liquid' ? 0.65 : 0.35,
                      ),
                      width: style == 'liquid' ? 1.2 : 1,
                    ),
                    gradient: style == 'liquid'
                        ? LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Colors.white.withValues(alpha: 0.35),
                              Colors.white.withValues(alpha: 0.05),
                              const Color(kRed).withValues(alpha: 0.08),
                            ],
                          )
                        : null,
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_replyTarget != null)
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '回复 @${_replyTarget!['user']}：${_replyTarget!['content']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF868D96),
                                ),
                              ),
                            ),
                            PrismIconButton(
                              icon: const Icon(Icons.close, size: 16),
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  setState(() => _replyTarget = null),
                            ),
                          ],
                        ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _replyCtrl,
                        builder: (_, value, __) {
                          final typing = value.text.trim().isNotEmpty ||
                              _replyTarget != null;
                          return Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _replyCtrl,
                                  focusNode: _replyFocus,
                                  onTap: () => _barVisible.value = true,
                                  minLines: 1,
                                  maxLines: 4,
                                  decoration: InputDecoration(
                                    hintText: _replyTarget == null
                                        ? '写评…'
                                        : '回复 @${_replyTarget!['user']}…',
                                    prefixIcon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                    prefixIconConstraints: const BoxConstraints(
                                      minWidth: 36,
                                      minHeight: 0,
                                    ),
                                    isDense: true,
                                    filled: true,
                                    fillColor: dark
                                        ? Colors.white.withValues(alpha: 0.12)
                                        : Colors.white.withValues(alpha: 0.75),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 11,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(999),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              if (typing) ...[
                                PrismIconButton(
                                  icon: const Icon(
                                    Icons.emoji_emotions_outlined,
                                  ),
                                  tooltip: '虎扑表情',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      showEmojiPicker(context, _replyCtrl),
                                ),
                                PrismFilledButton(
                                  onPressed: _sending ? null : _sendReply,
                                  child: Text(_sending ? '发送中' : '发送'),
                                ),
                              ] else ...[
                                _barAction(
                                  Icons.chat_bubble_outline,
                                  '${widget.post.replies > 0 ? widget.post.replies : _comments.length}',
                                  _jumpToComments,
                                ),
                                _barAction(
                                  _postLiked
                                      ? Icons.thumb_up
                                      : Icons.thumb_up_outlined,
                                  '${(widget.post.recommend > widget.post.lights ? widget.post.recommend : widget.post.lights) + (_postLiked ? 1 : 0)}',
                                  _togglePostLike,
                                  active: _postLiked,
                                ),
                                _barAction(
                                  _faved ? Icons.star : Icons.star_border,
                                  '收藏',
                                  () {
                                    _toggleFav();
                                    snack(
                                      context,
                                      _faved ? '已收藏' : '已取消收藏',
                                    );
                                  },
                                  active: _faved,
                                ),
                                _barAction(
                                  Icons.share_outlined,
                                  '分享',
                                  _sharePost,
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------- 我的（个人中心分割 + 收藏分组） ----------
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  String _group = '全部';
  Map<String, String> _profile = {};

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    if (!ExtraApi.loggedIn) return;
    try {
      final profile = await ExtraApi.myProfile();
      accountProfile.value = profile;
      if (mounted) setState(() => _profile = profile);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final favs =
        (Store.data['favorites'] as List? ?? []).map((e) => m(e)).toList();
    final groups = <String>{
      '全部',
      '未分组',
      ...favs.map((f) => s(f['group']).isEmpty ? '未分组' : s(f['group'])),
      ...List<String>.from(Store.data['favGroups'] ?? []),
    }.toList();
    final shown = _group == '全部'
        ? favs
        : favs
            .where(
              (f) => (s(f['group']).isEmpty ? '未分组' : s(f['group'])) == _group,
            )
            .toList();
    final loggedIn = ExtraApi.loggedIn;
    return PrismScaffold(
      appBar: topBar(context, '我的'),
      body: wideCenter(
          ListView(
            physics: const BouncingScrollPhysics(),
            children: [
              PrismCard(
                child: PrismInkWell(
                  onTap: loggedIn
                      ? () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => UserPage(
                                ExtraApi.uid,
                                name: _profile['name'] ?? '',
                                avatar: _profile['avatar'] ?? '',
                              ),
                            ),
                          )
                      : null,
                  child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
                  child: Row(
                    children: [
                      PrismAvatar(
                        radius: 30,
                        backgroundColor: const Color(kRed),
                        backgroundImage: (_profile['avatar'] ?? '').isEmpty
                            ? null
                            : NetImageProvider(_profile['avatar']!),
                        child: (_profile['avatar'] ?? '').isEmpty
                            ? const Icon(
                                Icons.person,
                                color: Colors.white,
                                size: 32,
                              )
                            : null,
                      ),
                      const SizedBox(width: 14),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            loggedIn
                                ? ((_profile['name'] ?? '').isEmpty
                                    ? '已登录'
                                    : _profile['name']!)
                                : '未登录',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            loggedIn
                                ? [
                                    _profile['level'] ?? '',
                                    if ((_profile['follow'] ?? '').isNotEmpty)
                                      '关注 ${_profile['follow']}',
                                    if ((_profile['fans'] ?? '').isNotEmpty)
                                      '粉丝 ${_profile['fans']}',
                                    if ((_profile['posts'] ?? '').isNotEmpty)
                                      '发帖 ${_profile['posts']}',
                                  ].where((x) => x.isNotEmpty).join(' · ')
                                : 'HupuHub · 无广告',
                            style: const TextStyle(color: Color(0xFF868D96)),
                          ),
                        ],
                      ),
                    ],
                  ),
                  ),
                ),
              ),
              PrismCard(
                child: Column(
                  children: [
                    PrismListTile(
                      leading: ValueListenableBuilder<int>(
                        valueListenable: unread,
                        builder: (_, v, __) => Badge(
                          isLabelVisible: v > 0 && !hideUnreadBadge.value,
                          label: Text(v > 99 ? '99+' : '$v'),
                          child: const Icon(
                            Icons.notifications_outlined,
                            color: Color(kRed),
                          ),
                        ),
                      ),
                      title: const Text('消息中心'),
                      subtitle: const Text('回复 / @我 / 点亮'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const MessagesPage()),
                      ),
                    ),
                    const PrismDivider(height: 1, indent: 56),
                    PrismListTile(
                      leading: const Icon(Icons.history, color: Color(kRed)),
                      title: const Text('浏览历史'),
                      subtitle: Text(
                        '${(Store.data[historyKey()] as List? ?? []).length} 条',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const HistoryPage()),
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                    const PrismDivider(height: 1, indent: 56),
                    PrismListTile(
                      leading: const Icon(Icons.article_outlined,
                          color: Color(kRed)),
                      title: const Text('我的发帖'),
                      subtitle: Text(
                          (_profile['posts'] ?? '').isEmpty
                              ? '我发布的帖子'
                              : '共 ${_profile['posts']} 篇'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        if (!loggedIn) {
                          snack(context, '请先登录');
                          return;
                        }
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => UserPage(ExtraApi.uid,
                                name: _profile['name'] ?? '',
                                avatar: _profile['avatar'] ?? '',
                                initialTab: 0),
                          ),
                        );
                      },
                    ),
                    const PrismDivider(height: 1, indent: 56),
                    PrismListTile(
                      leading: const Icon(Icons.forum_outlined,
                          color: Color(kRed)),
                      title: const Text('我的回帖'),
                      subtitle: Text(
                          (_profile['replies'] ?? '').isEmpty
                              ? '我回复的帖子'
                              : '共 ${_profile['replies']} 条'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        if (!loggedIn) {
                          snack(context, '请先登录');
                          return;
                        }
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => UserPage(ExtraApi.uid,
                                name: _profile['name'] ?? '',
                                avatar: _profile['avatar'] ?? '',
                                initialTab: 1),
                          ),
                        );
                      },
                    ),
                    const PrismDivider(height: 1, indent: 56),
                    PrismListTile(
                      leading:
                          const Icon(Icons.edit_outlined, color: Color(kRed)),
                      title: const Text('发帖'),
                      subtitle: const Text('选择专区发布文字/图片帖'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const NewPostPage()),
                      ),
                    ),
                    if (!loggedIn) ...[
                      const PrismDivider(height: 1, indent: 56),
                      PrismListTile(
                        leading: const Icon(Icons.login, color: Color(kRed)),
                        title: const Text('网页登录'),
                        subtitle: const Text('虎扑账号扫码/密码登录'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          final ok = await doWebLogin(context);
                          if (ok && mounted) {
                            setState(() {});
                            _loadProfile();
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Row(
                  children: [
                    const Text(
                      '我的收藏',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    PrismTextButton.icon(
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('新建分组'),
                      onPressed: () async {
                        final ctrl = TextEditingController();
                        final name = await showDialog<String>(
                          context: context,
                          builder: (_) => PrismAlertDialog(
                            title: const Text('新建分组'),
                            content: TextField(controller: ctrl),
                            actions: [
                              PrismTextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('取消'),
                              ),
                              PrismFilledButton(
                                onPressed: () =>
                                    Navigator.pop(context, ctrl.text.trim()),
                                child: const Text('确定'),
                              ),
                            ],
                          ),
                        );
                        if (name != null && name.isNotEmpty) {
                          final g = List<String>.from(
                            Store.data['favGroups'] ?? [],
                          );
                          if (!g.contains(name)) g.add(name);
                          Store.data['favGroups'] = g;
                          Store.save();
                          setState(() {});
                        }
                      },
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 42,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final g in groups)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(g),
                          selected: _group == g,
                          onSelected: (_) => setState(() => _group = g),
                        ),
                      ),
                  ],
                ),
              ),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: Text('暂无收藏，帖子页点星标收藏')),
                )
              else
                ...shown.map(
                  (f) => PostCard(
                      Post(s(f['tid']), s(f['title']), img: s(f['img']))),
                ),
            ],
          ),
          maxWidth: 880),
    );
  }
}


// ---------- 诊断页（不显示 Cookie 值） ----------
class DiagPage extends StatelessWidget {
  const DiagPage({super.key});

  String _report() {
    final fields = <String>[];
    for (final part in HupuApi.cookie.split(';')) {
      final p = part.trim();
      final eq = p.indexOf('=');
      if (eq > 0) fields.add('${p.substring(0, eq)}:长度${p.length - eq - 1}');
    }
    final uid = ExtraApi.uid;
    final masked = uid.length > 4
        ? '${uid.substring(0, 2)}***${uid.substring(uid.length - 2)}'
        : (uid.isEmpty ? '未登录' : '***');
    return [
      'HupuHub 诊断 v${Store.version}',
      '平台:${Platform.operatingSystem}',
      '登录uid(打码):$masked',
      'Cookie字段:${fields.isEmpty ? '无' : fields.join(' ')}',
      'ensure分支:${ExtraApi.ensureBranch}',
      '最近写操作:${ExtraApi.lastWriteDiag}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final text = _report();
    return PrismScaffold(
      appBar: topBar(context, '诊断信息'),
      body: wideCenter(
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SelectableText(text),
            const SizedBox(height: 16),
            PrismFilledButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (context.mounted) snack(context, '诊断信息已复制');
              },
              child: const Text('一键复制'),
            ),
          ],
        ),
        maxWidth: 880,
      ),
    );
  }
}

// ---------- 设置 ----------
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _cookieCtrl = TextEditingController(text: HupuApi.cookie);
  final _signCtrl = TextEditingController(
    text: s(Store.data['signature']),
  ); // 默认空
  @override
  void dispose() {
    _cookieCtrl.dispose();
    _signCtrl.dispose();
    super.dispose();
  }

  Widget _section(String title, List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: Row(
              children: [
                Container(width: 3, height: 15, color: const Color(kRed)),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
              ],
            ),
          ),
          PrismCard(child: Column(children: children)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final cacheMB =
        (PaintingBinding.instance.imageCache.currentSizeBytes / 1048576)
            .toStringAsFixed(1);
    return PrismScaffold(
      appBar: topBar(context, '设置'),
      body: wideCenter(
          ListView(
            physics: const BouncingScrollPhysics(),
            children: [
              _section('外观', [
                PrismListTile(
                  title: const Text('深色模式'),
                  trailing: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(value: ThemeMode.system, label: Text('跟随')),
                      ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                    ],
                    selected: {themeMode.value},
                    onSelectionChanged: (v) => setState(() {
                      themeMode.value = v.first;
                      Store.data['themeMode'] = v.first.name;
                      Store.save();
                    }),
                  ),
                ),
                PrismListTile(
                  title: const Text('字体大小'),
                  trailing: SegmentedButton<double>(
                    segments: const [
                      ButtonSegment(value: 0.9, label: Text('小')),
                      ButtonSegment(value: 1.0, label: Text('标准')),
                      ButtonSegment(value: 1.15, label: Text('大')),
                    ],
                    selected: {fontScale.value},
                    onSelectionChanged: (v) => setState(() {
                      fontScale.value = v.first;
                      Store.data['fontScale'] = v.first;
                      Store.save();
                    }),
                  ),
                ),
              ]),
              _section('阅读与消息', [
                PrismListTile(
                  title: const Text('帖子标题加粗'),
                  subtitle: const Text('关闭后列表标题用常规字重'),
                  trailing: BounceSwitch(value: titleBold.value, onChanged: (v) => setState(() {
                    titleBold.value = v;
                    Store.data['titleBold'] = v;
                    Store.save();
                  }),),
                ),
                PrismListTile(
                  title: const Text('屏蔽未读红点'),
                  subtitle: const Text('隐藏消息未读红点与数字角标'),
                  trailing: BounceSwitch(value: hideUnreadBadge.value, onChanged: (v) => setState(() {
                    hideUnreadBadge.value = v;
                    unread.value = unread.value; // 触发角标重建
                    Store.data['hideUnreadBadge'] = v;
                    Store.save();
                  }),),
                ),
              ]),
              _section('显示模式', [
                PrismListTile(
                  title: const Text('横竖屏'),
                  subtitle: const Text('自动：窗口宽度低于 760 自动竖屏；也可强制横屏/竖屏'),
                  trailing: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'auto', label: Text('自动')),
                      ButtonSegment(value: 'landscape', label: Text('横屏')),
                      ButtonSegment(value: 'portrait', label: Text('竖屏')),
                    ],
                    selected: {displayMode.value},
                    onSelectionChanged: (v) => setState(() {
                      displayMode.value = v.first;
                      Store.data['displayMode'] = v.first;
                      Store.save();
                    }),
                  ),
                ),
              ]),
              _section('底栏样式', [
                PrismListTile(
                  title: const Text('底栏玻璃'),
                  subtitle: const Text('磨砂玻璃 / 液态玻璃，本地保存'),
                  trailing: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'frosted', label: Text('磨砂')),
                      ButtonSegment(value: 'liquid', label: Text('液态')),
                    ],
                    selected: {bottomStyle.value},
                    onSelectionChanged: (v) => setState(() {
                      bottomStyle.value = v.first;
                      Store.data['bottomStyle'] = v.first;
                      Store.save();
                    }),
                  ),
                ),
                PrismListTile(
                  title: const Text('底栏显示'),
                  subtitle: const Text('常驻显示 / 上滑自动隐藏、停下显现'),
                  trailing: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'always', label: Text('常驻')),
                      ButtonSegment(value: 'auto', label: Text('隐藏')),
                    ],
                    selected: {bottomBarAlways.value ? 'always' : 'auto'},
                    onSelectionChanged: (v) => setState(() {
                      bottomBarAlways.value = v.first == 'always';
                      if (bottomBarAlways.value) {
                        bottomBarVisible.value = true;
                      }
                      Store.data['bottomBarAlways'] = bottomBarAlways.value;
                      Store.save();
                    }),
                  ),
                ),
              ]),
              _section('比赛提醒', [
                PrismListTile(
                  title: const Text('开赛提醒'),
                  subtitle: const Text('开赛前 10 分钟提醒，只推比赛不推新闻'),
                  trailing: BounceSwitch(value: Store.data['notifyKickoff'] != false, onChanged: (v) => setState(() {
                    Store.data['notifyKickoff'] = v;
                    Store.save();
                    refreshMatchNotify();
                  }),),
                ),
                PrismListTile(
                  title: const Text('完赛比分'),
                  subtitle: const Text('比赛结束后推送比分'),
                  trailing: BounceSwitch(value: Store.data['notifyFinal'] != false, onChanged: (v) => setState(() {
                    Store.data['notifyFinal'] = v;
                    Store.save();
                    refreshMatchNotify();
                  }),),
                ),
                PrismListTile(
                  title: const Text('只提醒我的主队'),
                  subtitle: Text(myTeams().isEmpty
                      ? '尚未选择主队，先到下方「我的主队」选择'
                      : '只提醒 ${myTeams().map((e) => e['name']).join('、')} 的比赛'),
                  trailing: BounceSwitch(value: Store.data['notifyMyTeamOnly'] != false, onChanged: (v) => setState(() {
                    Store.data['notifyMyTeamOnly'] = v;
                    Store.save();
                    refreshMatchNotify();
                  }),),
                ),
                PrismListTile(
                  title: const Text('夜间免打扰'),
                  subtitle: const Text('23:00-08:00 不推送'),
                  trailing: BounceSwitch(value: Store.data['notifyNightDnd'] != false, onChanged: (v) => setState(() {
                    Store.data['notifyNightDnd'] = v;
                    Store.save();
                    refreshMatchNotify();
                  }),),
                ),
                PrismListTile(
                  leading: const Icon(Icons.notifications_outlined,
                      color: Color(kRed)),
                  title: const Text('通知权限'),
                  subtitle: const Text('未授权时点此申请；被拒绝可去系统设置开启'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => requestNotifyPermission(context),
                ),
              ]),
              _section('存储', [
                PrismListTile(
                  title: const Text('图片缓存'),
                  subtitle: Text('当前 $cacheMB MB / 上限 256 MB'),
                  trailing: PrismTextButton(
                    child: const Text('清理'),
                    onPressed: () {
                      PaintingBinding.instance.imageCache.clear();
                      PaintingBinding.instance.imageCache.clearLiveImages();
                      setState(() {});
                    },
                  ),
                ),
              ]),
              _section('隐私', [
                for (final (key, label) in [
                  ('privacy_home', '主页可见'),
                  ('privacy_posts', '帖子回复可见'),
                  ('privacy_follow', '关注粉丝可见'),
                  ('privacy_stealth', '隐身模式'),
                ])
                  SwitchListTile(
                    title: Text(label),
                    subtitle: const Text('本地保存'),
                    value: Store.data[key] == true,
                    onChanged: (v) => setState(() {
                      Store.data[key] = v;
                      Store.save();
                    }),
                  ),
              ]),
              _section('回复签名', [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      TextField(
                        controller: _signCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          hintText: '默认空，可自定义',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: PrismFilledButton(
                          child: const Text('保存签名'),
                          onPressed: () {
                            Store.data['signature'] = _signCtrl.text;
                            Store.save();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ]),
              _section('登录', [
                PrismListTile(
                  leading: const Icon(Icons.login, color: Color(kRed)),
                  title: Text(ExtraApi.loggedIn ? '已登录（重新网页登录）' : '网页登录'),
                  subtitle: const Text('虎扑账号扫码/密码登录，自动抓取登录态'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final ok = await doWebLogin(context);
                    if (ok && mounted) {
                      _cookieCtrl.text = HupuApi.cookie;
                      setState(() {});
                    }
                  },
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      TextField(
                        controller: _cookieCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          hintText: '粘贴虎扑 Cookie（含 u=）',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          PrismTextButton(
                            child: const Text('退出登录'),
                            onPressed: () => setState(() {
                              HupuApi.cookie = '';
                              _cookieCtrl.clear();
                              Store.data['cookie'] = '';
                              Store.save();
                              unread.value = 0;
                            }),
                          ),
                          PrismFilledButton(
                            child: const Text('保存 Cookie'),
                            onPressed: () {
                              HupuApi.cookie = _cookieCtrl.text.trim();
                              Store.data['cookie'] = HupuApi.cookie;
                              Store.save();
                              setState(() {});
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ]),
              _section('我的主队', [
                PrismListTile(
                  leading: const Icon(Icons.sports_basketball,
                      color: Color(kRed)),
                  title: const Text('选择主队'),
                  subtitle: Text(myTeams().isEmpty
                      ? '未选择，首页「我的主队」频道显示选队引导'
                      : myTeams().map((e) => e['name']).join('、')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const MyTeamPickPage()),
                    );
                    if (mounted) setState(() {});
                  },
                ),
              ]),
              _section('账号安全', [
                SwitchListTile(
                  title: const Text('允许网页写操作（有风控风险）'),
                  subtitle: const Text(
                      '默认开启。点亮/点赞/回复/发帖走网页接口可能触发虎扑账号风控，风险自担；关闭后写操作将被拦截'),
                  value: ExtraApi.webWriteEnabled,
                  onChanged: (v) async {
                    if (!v) {
                      setState(() {
                        ExtraApi.webWriteEnabled = false;
                        Store.data['allowWebWrite'] = false;
                        Store.save();
                      });
                      return;
                    }
                    setState(() {
                      ExtraApi.webWriteEnabled = true;
                      Store.data['allowWebWrite'] = true;
                      Store.save();
                    });
                  },
                ),
              ]),
              _section('关于', [
                PrismListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child:
                        Image.asset('assets/icon.png', width: 40, height: 40),
                  ),
                  title: const Text('HupuHub'),
                  subtitle: const Text(
                    '简约、精致、无广告的虎扑第三方客户端\nhttps://github.com/pidanmax/HupuHub',
                  ),
                  trailing: Text('v${Store.version}'),
                ),
                PrismListTile(
                  leading: const Icon(Icons.system_update_alt,
                      color: Color(kRed)),
                  title: const Text('检查更新'),
                  subtitle: Text('当前版本 v${Store.version}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => checkForUpdate(context, manual: true),
                ),
                SwitchListTile(
                  title: const Text('启动时检查更新'),
                  subtitle: const Text('有新版时弹窗提醒，无新版不打扰'),
                  value: Store.data['autoUpdateCheck'] != false,
                  onChanged: (v) => setState(() {
                    Store.data['autoUpdateCheck'] = v;
                    Store.save();
                  }),
                ),
                PrismListTile(
                  leading:
                      const Icon(Icons.bug_report_outlined, color: Color(kRed)),
                  title: const Text('诊断信息'),
                  subtitle: const Text('写操作排查用，不含 Cookie 值，可一键复制'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const DiagPage()),
                  ),
                ),
              ]),
              const SizedBox(height: 24),
            ],
          ),
          maxWidth: 880),
    );
  }
}


// ---------- 软件内更新 ----------
Future<void> _openInBrowser(BuildContext context, String url) async {
  try {
    if (Platform.isAndroid) {
      await nativeChannel.invokeMethod('openUrl', {'url': url});
      return;
    }
    if (Platform.isMacOS) {
      await Process.start('open', [url]);
      return;
    }
    if (Platform.isWindows) {
      await Process.start('rundll32', ['url.dll,FileProtocolHandler', url]);
      return;
    }
  } catch (_) {}
  await Clipboard.setData(ClipboardData(text: url));
  if (context.mounted) snack(context, '链接已复制，请到浏览器粘贴打开');
}

Future<void> checkForUpdate(BuildContext context,
    {required bool manual}) async {
  ReleaseInfo info;
  try {
    info = await fetchLatestRelease();
  } catch (e) {
    if (!manual || !context.mounted) return; // 静默检查失败不打扰
    await showDialog<void>(
      context: context,
      builder: (_) => PrismAlertDialog(
        title: const Text('检查更新失败'),
        content: Text('${friendlyError(e)}\n\n网络不稳时可稍后重试，或去浏览器下载。'),
        actions: [
          PrismTextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭')),
          PrismFilledButton(
            onPressed: () {
              Navigator.pop(context);
              _openInBrowser(context, kReleasesPage);
            },
            child: const Text('去浏览器下载'),
          ),
        ],
      ),
    );
    return;
  }
  if (!context.mounted) return;
  if (!info.isNewer) {
    if (manual) snack(context, '已是最新版 v${Store.version}');
    return;
  }
  final asset = info.platformAsset;
  final go = await showDialog<bool>(
    context: context,
    builder: (_) => PrismAlertDialog(
      title: Text('发现新版本 v${info.version}'),
      content: SingleChildScrollView(
        child: Text(
          '当前版本 v${Store.version}\n\n'
          '${info.notes.isEmpty ? '暂无更新说明' : info.notes}'
          '${Platform.isIOS ? '\n\niOS 为未签名版，请下载后用 AltStore / SideStore 等自签更新。' : ''}',
        ),
      ),
      actions: [
        PrismTextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('关闭')),
        PrismTextButton(
          onPressed: () {
            Navigator.pop(context, false);
            _openInBrowser(context, info.htmlUrl);
          },
          child: const Text('去浏览器下载'),
        ),
        if (asset != null && !Platform.isIOS)
          PrismFilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('立即更新')),
      ],
    ),
  );
  if (go != true || asset == null || !context.mounted) return;
  await _downloadAndInstall(context, info, asset);
}

Future<void> _downloadAndInstall(
  BuildContext context,
  ReleaseInfo info,
  (String, ReleaseAsset) asset,
) async {
  final (name, releaseAsset) = asset;
  final dir = Directory('${Directory.systemTemp.path}/hupuhub-update');
  final dest = '${dir.path}/$name';
  final progress = ValueNotifier<double>(0);
  final source = ValueNotifier<String>('准备中');
  var dialogOpen = true;
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PrismAlertDialog(
      title: Text('正在下载 v${info.version}'),
      content: ValueListenableBuilder<double>(
        valueListenable: progress,
        builder: (_, v, __) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PrismLinearProgress(value: v < 0 ? null : v),
            const SizedBox(height: 12),
            Text(v < 0 ? '下载中…' : '下载中 ${(v * 100).toStringAsFixed(0)}%'),
            const SizedBox(height: 6),
            ValueListenableBuilder<String>(
              valueListenable: source,
              builder: (_, src, __) => Text('下载源：$src',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ),
      ),
      actions: [
        PrismTextButton(
          onPressed: () {
            dialogOpen = false;
            Navigator.pop(context);
          },
          child: const Text('后台继续'),
        ),
      ],
    ),
  ));
  File file;
  try {
    file = await downloadAssetMulti(releaseAsset, dest,
        (v) => progress.value = v, (src) => source.value = src);
  } catch (e) {
    if (dialogOpen && context.mounted) Navigator.pop(context);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => PrismAlertDialog(
        title: const Text('下载失败'),
        content: Text('${friendlyError(e)}\n\n可重试，或去浏览器下载。'),
        actions: [
          PrismTextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭')),
          PrismFilledButton(
            onPressed: () {
              Navigator.pop(context);
              _openInBrowser(context, info.htmlUrl);
            },
            child: const Text('去浏览器下载'),
          ),
        ],
      ),
    );
    return;
  }
  if (dialogOpen && context.mounted) Navigator.pop(context);
  if (!context.mounted) return;

  if (Platform.isAndroid) {
    var result = '';
    try {
      result =
          await nativeChannel.invokeMethod<String>('installApk', {
                'path': file.path,
              }) ??
              '';
    } catch (_) {}
    if (result == 'no_permission' && context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (_) => PrismAlertDialog(
          title: const Text('需要安装权限'),
          content: const Text(
              '系统需要允许 HupuHub「安装未知应用」才能拉起安装。点「去设置」开启后，回到软件再点一次检查更新即可（安装包已下载）。'),
          actions: [
            PrismTextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭')),
            PrismFilledButton(
              onPressed: () {
                Navigator.pop(context);
                nativeChannel.invokeMethod('requestInstallPermission');
              },
              child: const Text('去设置'),
            ),
          ],
        ),
      );
    } else if (result != 'ok' && context.mounted) {
      snack(context, '无法拉起安装界面，安装包在 ${file.path}');
    }
    return;
  }

  if (Platform.isWindows) {
    // 解压到临时目录，写更新器 bat：等本进程退出后覆盖并重启
    final extractDir = Directory('${dir.path}/extract');
    if (extractDir.existsSync()) extractDir.deleteSync(recursive: true);
    extractDir.createSync(recursive: true);
    final ps = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      "Expand-Archive -LiteralPath '${file.path}' -DestinationPath '${extractDir.path}' -Force",
    ]);
    if (ps.exitCode != 0) {
      if (context.mounted) {
        snack(context, '解压失败，压缩包在 ${file.path}，请手动解压替换');
      }
      return;
    }
    final exe = File(Platform.resolvedExecutable);
    final bat = File('${dir.path}/update.bat');
    bat.writeAsStringSync(
      '@echo off\r\n'
      'timeout /t 2 /nobreak >nul\r\n'
      'xcopy /E /Y /I "${extractDir.path}\\*" "${exe.parent.path}\\" >nul\r\n'
      'start "" "${exe.path}"\r\n',
    );
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => PrismAlertDialog(
        title: const Text('下载完成'),
        content: const Text('点「立即重启更新」后软件将关闭、替换为新版并自动重启。'),
        actions: [
          PrismTextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('稍后')),
          PrismFilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('立即重启更新')),
        ],
      ),
    );
    if (go == true) {
      await Process.start('cmd', ['/c', bat.path],
          mode: ProcessStartMode.detached);
      exit(0);
    }
    return;
  }

  if (Platform.isMacOS) {
    final extractDir = Directory('${dir.path}/extract');
    if (extractDir.existsSync()) extractDir.deleteSync(recursive: true);
    extractDir.createSync(recursive: true);
    final uz = await Process.run(
        '/usr/bin/unzip', ['-o', file.path, '-d', extractDir.path]);
    final app = extractDir
        .listSync()
        .whereType<Directory>()
        .where((d) => d.path.endsWith('.app'))
        .firstOrNull;
    if (uz.exitCode != 0 || app == null) {
      if (context.mounted) {
        snack(context, '解压失败，压缩包在 ${file.path}，请手动解压替换');
      }
      return;
    }
    // 当前 App 路径：.../HupuHub.app/Contents/MacOS/hupuhub
    final exe = File(Platform.resolvedExecutable);
    final currentApp = exe.parent.parent.parent.path;
    final sh = File('${dir.path}/update.sh');
    sh.writeAsStringSync(
      '#!/bin/sh\n'
      'sleep 2\n'
      'rm -rf "$currentApp"\n'
      'cp -R "${app.path}" "$currentApp"\n'
      'open "$currentApp"\n',
    );
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => PrismAlertDialog(
        title: const Text('下载完成'),
        content: const Text(
            '点「立即重启更新」后软件将关闭、替换为新版并自动重启。若系统提示无法打开，请右键 App → 打开（ad-hoc 签名）。'),
        actions: [
          PrismTextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('稍后')),
          PrismFilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('立即重启更新')),
        ],
      ),
    );
    if (go == true) {
      await Process.start('/bin/sh', [sh.path],
          mode: ProcessStartMode.detached);
      exit(0);
    }
    return;
  }
}

// ---------- 网页登录 ----------
Future<bool> doWebLogin(BuildContext context) async {
  final cookie = await webLoginNative();
  bool valid(String c) => c.split(';').any((part) {
        final p = part.trim();
        return p.startsWith('u=') && p.length > 2;
      });
  if (valid(cookie)) {
    HupuApi.cookie = cookie;
    Store.data['cookie'] = cookie;
    Store.save();
    unread.value = await ExtraApi.unreadCount();
    if (context.mounted) snack(context, '登录成功');
    return true;
  }
  if (!context.mounted) return false;
  // 非安卓/原生通道不可用：系统浏览器打开 + 粘贴 Cookie 兜底
  final ctrl = TextEditingController();
  final pasted = await showDialog<String>(
    context: context,
    builder: (_) => PrismAlertDialog(
      title: const Text('网页登录'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('安卓版将直接打开虎扑登录页；当前环境请在浏览器登录虎扑后，粘贴含 u= 的 Cookie。'),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: '粘贴虎扑 Cookie（含 u=）',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        PrismTextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        PrismFilledButton(
          onPressed: () => Navigator.pop(context, ctrl.text.trim()),
          child: const Text('保存登录'),
        ),
      ],
    ),
  );
  if (pasted != null && valid(pasted)) {
    HupuApi.cookie = pasted;
    Store.data['cookie'] = pasted;
    Store.save();
    unread.value = await ExtraApi.unreadCount();
    if (context.mounted) snack(context, '登录成功');
    return true;
  }
  if (pasted != null && pasted.isNotEmpty && context.mounted) {
    snack(context, 'Cookie 缺少 u= 登录段');
  }
  return false;
}

// ---------- 消息中心 ----------
