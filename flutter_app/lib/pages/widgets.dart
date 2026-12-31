part of '../main.dart';

class NetImageProvider extends ImageProvider<NetImageProvider> {
  final String url;
  const NetImageProvider(this.url);
  @override
  Future<NetImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<NetImageProvider>(this);
  @override
  ImageStreamCompleter loadImage(
    NetImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: () async {
        final bytes = await httpFetchBytes(key.url);
        final buffer = await ImmutableBuffer.fromUint8List(bytes);
        return decode(buffer);
      }(),
      scale: 1.0,
      debugLabel: key.url,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NetImageProvider && other.url == url;
  @override
  int get hashCode => url.hashCode;
}

Widget netImg(String url, {double? w, double? h, BoxFit fit = BoxFit.cover}) {
  Widget placeholder() => Builder(
        builder: (context) => Container(
          width: w,
          height: h,
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF17171A)
              : const Color(0xFFF0F1F3),
          alignment: Alignment.center,
          child: (w != null && w >= 36)
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.broken_image_outlined,
                        size: 20, color: Color(0xFFB8BCC4)),
                    if (w >= 80 && (h ?? 0) >= 60)
                      const Text('图片加载失败',
                          style: TextStyle(
                              fontSize: 10, color: Color(0xFFB8BCC4))),
                  ],
                )
              : null,
        ),
      );
  if (url.isEmpty)
    return (w == null && h == null) ? const SizedBox.shrink() : placeholder();
  return Image(
    image: (w == null
            ? NetImageProvider(url)
            : ResizeImage(NetImageProvider(url), width: (w * 3).toInt()))
        as ImageProvider<Object>,
    width: w,
    height: h,
    fit: fit,
    loadingBuilder: (_, child, progress) =>
        progress == null ? child : placeholder(),
    frameBuilder: (_, child, frame, sync) => sync || frame != null
        ? AnimatedOpacity(
            opacity: 1,
            duration: const Duration(milliseconds: 180),
            child: child,
          )
        : placeholder(),
    errorBuilder: (_, __, ___) => placeholder(),
  );
}

/// 官方频道/分区标签栏：白底、黑字、选中红字加粗 + 红色短下划线
Widget officialTabs({
  required List<String> labels,
  required int selected,
  required ValueChanged<int> onTap,
  VoidCallback? onDoubleTapSelected,
  bool expand = false,
  bool selectedBlack = false,
}) =>
    _OfficialTabs(
      labels: labels,
      selected: selected,
      onTap: onTap,
      onDoubleTapSelected: onDoubleTapSelected,
      expand: expand,
      selectedBlack: selectedBlack,
    );

/// 官方标签栏：左右滑页面时频道栏同步滚动跟随，下划线全程滑动，
/// 标签字号/颜色随滑动进度渐变（抄官方滑动动画）
class _OfficialTabs extends StatefulWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onTap;
  final VoidCallback? onDoubleTapSelected;
  final bool expand;
  final bool selectedBlack;
  const _OfficialTabs({
    required this.labels,
    required this.selected,
    required this.onTap,
    this.onDoubleTapSelected,
    this.expand = false,
    this.selectedBlack = false,
  });
  @override
  State<_OfficialTabs> createState() => _OfficialTabsState();
}

class _OfficialTabsState extends State<_OfficialTabs> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double _tabW(int n) => widget.labels[n].length * 16.0 + 30;

  void _follow(double prog) {
    if (widget.expand || !_scroll.hasClients) return;
    final pos = (widget.selected + prog).clamp(
      0.0,
      widget.labels.length - 1.0,
    );
    final lo = pos.floor();
    final frac = pos - lo;
    var center = 6.0;
    for (var n = 0; n < lo; n++) {
      center += _tabW(n);
    }
    center += _tabW(lo) / 2;
    if (frac > 0 && lo + 1 < widget.labels.length) {
      center += (_tabW(lo) / 2 + _tabW(lo + 1) / 2) * frac;
    }
    final target = (center - _scroll.position.viewportDimension / 2).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if ((target - _scroll.offset).abs() > 0.5) _scroll.jumpTo(target);
  }

  Widget _tab(int n, double prog, bool dark) {
    final d = (widget.selected + prog) - n;
    final selT = (1 - d.abs()).clamp(0.0, 1.0);
    final sel = d.abs() < 0.5;
    final base = dark ? const Color(0xFF9A9AA0) : const Color(0xFF4A4F57);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: sel ? widget.onDoubleTapSelected : null,
      onTap: () => widget.onTap(n),
      child: Container(
        width: widget.expand ? null : _tabW(n),
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(horizontal: widget.expand ? 4 : 0),
        child: Text(
          widget.labels[n],
          maxLines: 1,
          style: TextStyle(
            fontSize: 15 + selT,
            height: 1.2,
            fontWeight: FontWeight.w600,
            fontVariations: [FontVariation('wght', 400 + 300 * selT)],
            color: Color.lerp(
              base,
              widget.selectedBlack
                  ? (dark ? Colors.white : const Color(0xFF111318))
                  : const Color(kRed),
              selT,
            ),
          ),
        ),
      ),
    );
  }

  // 唯一一条连续下划线：按滑动进度在相邻标签中心间插值平移+宽度渐变，
  // 不再每标签各画一段（旧实现多段红线断续的根源）
  Widget _underline(double prog, double Function(int) centerOf) {
    final pos = (widget.selected + prog).clamp(
      0.0,
      widget.labels.length - 1.0,
    );
    final lo = pos.floor();
    final hi = (lo + 1).clamp(0, widget.labels.length - 1);
    final frac = pos - lo;
    final center = centerOf(lo) + (centerOf(hi) - centerOf(lo)) * frac;
    double wOf(int n) => widget.labels[n].length * 15.0 + 6;
    final w = wOf(lo) + (wOf(hi) - wOf(lo)) * frac;
    return Positioned(
      left: center - w / 2,
      bottom: 3,
      child: Container(
        width: w,
        height: 3,
        decoration: BoxDecoration(
          color: const Color(kRed),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<double>(
      valueListenable: tabSwipeProgress,
      builder: (_, prog, __) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _follow(prog));
        return Container(
          height: 42,
          width: double.infinity,
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF050505) : Colors.white,
            border: Border(
              bottom: BorderSide(
                color: dark ? const Color(0xFF1E1E22) : const Color(0xFFE9EAED),
                width: 0.5,
              ),
            ),
          ),
          child: widget.expand
              ? LayoutBuilder(
                  builder: (_, c) {
                    final cell = c.maxWidth / widget.labels.length;
                    return Stack(
                      children: [
                        Row(
                          children: [
                            for (var n = 0; n < widget.labels.length; n++)
                              Expanded(child: _tab(n, prog, dark)),
                          ],
                        ),
                        _underline(prog, (n) => cell * n + cell / 2),
                      ],
                    );
                  },
                )
              : SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Stack(
                    children: [
                      Row(
                        children: [
                          for (var n = 0; n < widget.labels.length; n++)
                            _tab(n, prog, dark),
                        ],
                      ),
                      _underline(prog, (n) {
                        var x = 0.0;
                        for (var k = 0; k < n; k++) {
                          x += _tabW(k);
                        }
                        return x + _tabW(n) / 2;
                      }),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// 官方小徽标（置顶/精华/首发等）
Widget officialBadge(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(kRed).withValues(alpha: .09),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          height: 1.25,
          color: Color(kRed),
          fontWeight: FontWeight.w600,
        ),
      ),
    );

/// 不透明整页推入转场：旧 MaterialPageRoute 中间帧新旧页文字重叠拖影
/// （专题页真机反馈）。新页带不透明背景整页滑入，旧页同步左移变暗，
/// 中间帧零重叠。
Route<T> pushRoute<T>(Widget page) => PageRouteBuilder<T>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, __, ___) => ColoredBox(
        color: Colors.transparent,
        child: page,
      ),
      transitionsBuilder: (context, anim, secondary, child) {
        final curved = CurvedAnimation(parent: anim, curve: kMotionCurve);
        final bg = Theme.of(context).scaffoldBackgroundColor;
        return Stack(
          children: [
            Positioned.fill(
              child: SlideTransition(
                position: Tween(
                  begin: Offset.zero,
                  end: const Offset(-0.18, 0),
                ).animate(CurvedAnimation(
                  parent: secondary,
                  curve: kMotionCurve,
                )),
                child: ColoredBox(color: bg),
              ),
            ),
            SlideTransition(
              position: Tween(
                begin: const Offset(1, 0),
                end: Offset.zero,
              ).animate(curved),
              child: ColoredBox(color: bg, child: child),
            ),
          ],
        );
      },
    );

class PostCard extends StatelessWidget {
  final Post post;
  final bool fill;
  const PostCard(this.post, {super.key, this.fill = false});
  @override
  Widget build(BuildContext context) {
    if (post.tid.startsWith('hot:')) return _hotCard(context);
    final meta = post.author;
    return PrismCard(
      child: PrismInkWell(
        borderRadius: BorderRadius.circular(8),
        hoverColor: const Color(kRed).withValues(alpha: 0.04),
        onTap: () => Navigator.push(
          context,
          pushRoute(
            post.tid.startsWith('subject:')
                ? SubjectPage(post)
                : post.tid.startsWith('hot:') ||
                        post.tid.startsWith('search:')
                    ? SearchPage(initialQuery: post.title)
                    : PostPage(post),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
          child: Row(
            crossAxisAlignment:
                fill ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (post.pinned || post.label.isNotEmpty) ...[
                      officialBadge(post.pinned ? '置顶' : post.label),
                      const SizedBox(height: 6),
                    ],
                    ValueListenableBuilder<bool>(
                      valueListenable: titleBold,
                      builder: (_, bold, __) => Text(
                        post.title,
                        style: TextStyle(
                          fontSize: 16.5,
                          height: 1.38,
                          fontWeight:
                              bold ? FontWeight.w600 : FontWeight.w400,
                        ),
                        maxLines: fill ? 2 : 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (fill) const Spacer() else const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              if (meta.isNotEmpty)
                                Flexible(
                                  child: Text(
                                    meta,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF868D96),
                                    ),
                                  ),
                                ),
                              if (post.time.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Flexible(child: Text(
                                  post.time.length > 11 ? post.time.substring(5) : post.time,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF868D96),
                                  ),)),
                              ],
                            ],
                          ),
                        ),
                        if (!post.tid.startsWith('hot:') && !post.tid.startsWith('search:')) ...[
                          const SizedBox(width: 12),
                          const Icon(
                            Icons.mode_comment_outlined,
                            size: 13,
                            color: Color(0xFF8A9099),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${post.replies}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF868D96),
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Icon(
                            Icons.thumb_up_outlined,
                            size: 13,
                            color: Color(0xFF8A9099),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${post.lights}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF868D96),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (post.img.isNotEmpty) ...[
                const SizedBox(width: 14),
                Align(
                  alignment: Alignment.topCenter,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                        width: 108,
                        child: AspectRatio(
                            aspectRatio: 4 / 3,
                            child: netImg(post.img, w: 108, h: 81))),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
  /// 热榜纯文字卡片：左大排名数字，中话题名+热度条，右热度数值。
  /// 无配图也不空，优雅不花哨；前三名虎扑红，其余深灰（暗黑提亮）。
  Widget _hotCard(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rank = post.hotRank;
    final heat = post.hotHeat;
    final rankColor = rank > 0 && rank <= 3
        ? const Color(kRed)
        : (dark ? const Color(0xFF9AA3AE) : const Color(0xFF6B7280));
    final heatText = heat >= 10000
        ? '${(heat / 10000).toStringAsFixed(1)}万'
        : '$heat';
    // 热度条：以 1000 万为满格的平方根刻度，低热度也看得见差距
    final frac = heat <= 0
        ? 0.0
        : (heat / 10000000).clamp(0.0, 1.0);
    final barFrac = frac <= 0 ? 0.0 : (frac * frac + 2 * frac) / 3;
    return PrismCard(
      child: PrismInkWell(
        borderRadius: BorderRadius.circular(8),
        hoverColor: const Color(kRed).withValues(alpha: 0.04),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SearchPage(initialQuery: post.title),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 46,
                child: Text(
                  rank > 0 ? '$rank' : '—',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: rank >= 10 ? 26 : 30,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: rankColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      post.title,
                      style: const TextStyle(
                        fontSize: 16.5,
                        height: 1.38,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 9),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: barFrac.clamp(0.04, 1.0)),
                        duration: const Duration(milliseconds: 650),
                        curve: kMotionCurve,
                        builder: (_, v, __) => PrismLinearProgress(
                        value: v,
                        minHeight: 5,
                        backgroundColor: dark
                            ? const Color(0xFF26262B)
                            : const Color(0xFFF0F1F3),
                        valueColor: AlwaysStoppedAnimation(
                          const Color(kRed).withValues(
                              alpha: rank > 0 && rank <= 3 ? 0.9 : 0.45),
                        ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.local_fire_department,
                          size: 15,
                          color: const Color(kRed)
                              .withValues(alpha: 0.85)),
                      const SizedBox(width: 3),
                      RollingNumber(
                        heatText,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: dark
                              ? const Color(0xFFE8ECF1)
                              : const Color(0xFF2F3640),
                          fontFeatures: const [
                            FontFeature.tabularFigures()
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    '热度',
                    style: TextStyle(
                      fontSize: 11,
                      color: Color(0xFF868D96),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

}

/// 右滑返回提示（边缘右滑出现红色胶囊箭头）
class SwipeBack extends StatefulWidget {
  final Widget child;
  const SwipeBack({super.key, required this.child});
  @override
  State<SwipeBack> createState() => _SwipeBackState();
}

class _SwipeBackState extends State<SwipeBack> {
  double _dx = 0;
  bool _tracking = false;
  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (d) {
            _tracking = d.localPosition.dx < 48;
            _dx = 0;
          },
          onHorizontalDragUpdate: (d) {
            if (!_tracking) return;
            setState(() => _dx = (_dx + d.delta.dx).clamp(0, 120));
          },
          onHorizontalDragEnd: (_) {
            if (_tracking && _dx > 70 && Navigator.canPop(context)) {
              Navigator.pop(context);
            }
            setState(() {
              _dx = 0;
              _tracking = false;
            });
          },
          child: widget.child,
        ),
        if (_tracking && _dx > 2)
          Positioned(
            left: (_dx / 120 * 18).clamp(0, 18),
            top: MediaQuery.of(context).size.height / 2 - 36,
            child: IgnorePointer(
              child: Opacity(
                opacity: (0.9 + _dx / 120 * 0.1).clamp(0, 1),
                child: Container(
                  width: 44,
                  height: 72,
                  decoration: BoxDecoration(
                    color: const Color(kRed),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 8),
                    ],
                  ),
                  child: const Icon(
                    Icons.chevron_left,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 双击顶栏回顶部（全端）：在当前页元素树里找可见的纵向滚动区，
/// 选滚动最深的一个平滑回顶。用 Listener 手工判双击，不进手势竞技场，
/// 顶栏按钮单击不延迟；返回键区（左 56）不触发。
DateTime _lastTopBarTap = DateTime.fromMillisecondsSinceEpoch(0);

void scrollPageToTop(BuildContext context) {
  final screen = MediaQuery.sizeOf(context);
  ScrollPosition? best;
  var bestScore = -1.0;
  void visit(Element e) {
    if (e.widget is Scrollable) {
      final st = (e as StatefulElement).state;
      if (st is ScrollableState) {
        final pos = st.position;
        final ro = e.renderObject;
        if (pos.axis == Axis.vertical &&
            pos.hasContentDimensions &&
            pos.pixels > 0 &&
            ro is RenderBox &&
            ro.hasSize &&
            ro.size.height > 200) {
          final topLeft = ro.localToGlobal(Offset.zero);
          final visible = topLeft.dy < screen.height &&
              topLeft.dy + ro.size.height > 0 &&
              topLeft.dx < screen.width &&
              topLeft.dx + ro.size.width > 0;
          if (visible) {
            final score = pos.pixels + ro.size.height;
            if (score > bestScore) {
              bestScore = score;
              best = pos;
            }
          }
        }
      }
    }
    e.visitChildren(visit);
  }

  (context as Element).visitChildren(visit);
  best?.animateTo(
    0,
    duration: const Duration(milliseconds: 380),
    curve: Curves.easeOutCubic,
  );
}

PreferredSizeWidget topBar(
  BuildContext context,
  String title, {
  List<Widget>? actions,
}) {
  return PreferredSize(
    preferredSize: const Size.fromHeight(46),
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (e.localPosition.dx < 56) return;
        final now = DateTime.now();
        if (now.difference(_lastTopBarTap).inMilliseconds < 350) {
          _lastTopBarTap = DateTime.fromMillisecondsSinceEpoch(0);
          scrollPageToTop(context);
        } else {
          _lastTopBarTap = now;
        }
      },
      child: PrismAppBar(
        toolbarHeight: 46,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: actions,
      ),
    ),
  );
}

// ---------- 左右滑动切换顶栏频道/标签（页面跟随手指丝滑过渡） ----------
class TabSwipe extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  const TabSwipe({super.key, required this.child, this.onPrev, this.onNext});
  @override
  State<TabSwipe> createState() => _TabSwipeState();
}

class _TabSwipeState extends State<TabSwipe>
    with SingleTickerProviderStateMixin {
  double _offset = 0;
  double _from = 0;
  double _to = 0;
  bool _followTabs = true; // 切页后下划线已到新标签，不再跟随位移
  // 根源：late final 懒初始化，未滑动就退出时 dispose 才首次访问 _anim，
  // 在 dispose 里创建 AnimationController 抛初始化异常。改 initState 创建。
  late final AnimationController _anim;
  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this)
      ..addListener(() {
      if (!mounted) return;
      final t = kMotionCurve.transform(_anim.value); // Motion 弹簧布局缓动
      setState(() => _offset = _from + (_to - _from) * t);
      if (_followTabs) {
        final w = MediaQuery.of(context).size.width;
          tabSwipeProgress.value = (-_offset / w).clamp(-1.0, 1.0);
        }
      });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  // 单段连续动画：时长按剩余距离/速度算，无停顿、无吸附等待
  void _animateTo(double target, {double velocity = 0}) {
    _from = _offset;
    _to = target;
    final dist = (target - _offset).abs();
    final speed = velocity.abs() > 900 ? velocity.abs() : 1600.0;
    final ms = (dist / speed * 1000).clamp(120.0, 280.0).round();
    _anim.duration = Duration(milliseconds: ms);
    _anim.forward(from: 0);
  }

  void _onUpdate(DragUpdateDetails d) {
    _anim.stop();
    _followTabs = true;
    var next = _offset + d.delta.dx; // 1:1 跟随手指，不封顶
    if ((next > 0 && widget.onPrev == null) ||
        (next < 0 && widget.onNext == null)) {
      next = _offset + d.delta.dx * 0.35; // 到边阻尼
    }
    final w = MediaQuery.of(context).size.width;
    setState(() => _offset = next.clamp(-w, w));
    tabSwipeProgress.value = (-_offset / w).clamp(-1.0, 1.0);
  }

  void _onEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final width = MediaQuery.of(context).size.width;
    final goNext = (_offset < -48 || v < -260) && widget.onNext != null;
    final goPrev = (_offset > 48 || v > 260) && widget.onPrev != null;
    if (!goNext && !goPrev) {
      _animateTo(0, velocity: v);
      return;
    }
    // 松手立即切页：新页从对侧同方向连续滑入，
    // 起点保留当前位移量，整段手势+动画一气呵成，不停顿
    if (goNext) {
      widget.onNext!.call();
      _offset = width + _offset; // _offset 为负，新页已滑入相应距离
    } else {
      widget.onPrev!.call();
      _offset = -width + _offset;
    }
    // 进度相对新选中页连续：新页位移公式 -offset/w 正好衔接切页前进度，
    // 旧实现清零致下划线/标签栏瞬间跳一格闪烁。
    _followTabs = true;
    tabSwipeProgress.value = (-_offset / width).clamp(-1.0, 1.0);
    setState(() {});
    _animateTo(0, velocity: v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _onUpdate,
      onHorizontalDragEnd: _onEnd,
      onHorizontalDragCancel: () => _animateTo(0),
      child: Transform.translate(
        offset: Offset(_offset, 0),
        child: widget.child,
      ),
    );
  }
}

// ---------- 浏览历史（按账号隔离，上限 300） ----------
String historyKey() =>
    'history_${ExtraApi.uid.isEmpty ? 'guest' : ExtraApi.uid}';

void recordHistory(Post post) {
  final list = List.of(Store.data[historyKey()] as List? ?? []);
  list.removeWhere((e) => s(m(e)['tid']) == post.tid);
  list.insert(0, {
    'tid': post.tid,
    'title': post.title,
    'img': post.img,
    'author': post.author,
    'label': post.label,
    'time': DateTime.now().millisecondsSinceEpoch,
  });
  Store.data[historyKey()] = list.take(300).toList();
  Store.save();
}

// ---------- 原生通道（安卓选图/网页登录，零依赖） ----------
const nativeChannel = MethodChannel('hupuhub/native');

Future<List<List<int>>> pickImagesNative() async {
  try {
    final r = await nativeChannel.invokeListMethod<dynamic>('pickImages');
    if (r == null) return [];
    return r.map((e) => (e as List).cast<int>()).toList();
  } catch (_) {
    return [];
  }
}

Future<String> webLoginNative() async {
  try {
    final raw = await nativeChannel.invokeMethod<String>('webLogin') ?? '';
    final nl = raw.indexOf('\n');
    if (nl > 0 &&
        (raw.startsWith('ok\n') || raw.startsWith('timeout\n'))) {
      return raw.substring(nl + 1);
    }
    return raw;
  } catch (_) {
    return '';
  }
}

/// 安卓：打开虎扑网页让数美 JS 生成 smidV2 风控 Cookie 并回带
/// 全部 Cookie（纯 HTTP 请求执行不了 JS，拿不到该 Cookie，
/// 这是 v1.0.67 预热无效、点亮仍被判风险的根源）。
Future<(String, String)> refreshRiskCookieNative() async {
  try {
    final raw =
        await nativeChannel.invokeMethod<String>(
            'refreshCookies', {'cookie': HupuApi.cookie}) ??
        '';
    final nl = raw.indexOf('\n');
    if (nl > 0) return (raw.substring(0, nl), raw.substring(nl + 1));
    return ('unknown', raw);
  } catch (_) {
    return ('error', '');
  }
}

/// 写操作前确保风控 Cookie 在位：缺失时安卓自动网页补齐并
/// 合并持久化；仍缺失返回 false，由调用方给明确引导。
Future<bool> ensureRiskCookie() async {
  if (Platform.isAndroid) {
    // 写操作在已登录 WebView 页面内 fetch，真实网页环境
    // 自带完整 Cookie/数美指纹，不再靠原生请求模拟
    ExtraApi.ensureBranch = 'WebView页面内fetch（smidV2长度${ExtraApi.shumeiId.length}）';
    return true;
  }
  if (ExtraApi.hasShumei) {
    ExtraApi.ensureBranch = '短路（smidV2长度${ExtraApi.shumeiId.length}）';
    return true;
  }
  if (!Platform.isAndroid) {
    ExtraApi.ensureBranch = '非安卓无补齐路径（smidV2长度${ExtraApi.shumeiId.length}）';
    return false;
  }
  final (status, got) = await refreshRiskCookieNative();
  if (got.isNotEmpty) {
    final merged = mergeSetCookies(HupuApi.cookie, got.split(';'));
    if (merged != HupuApi.cookie) {
      HupuApi.cookie = merged;
      Store.data['cookie'] = merged;
      Store.save();
    }
  }
  ExtraApi.ensureBranch =
      '弹窗补齐 status=$status smidV2长度${ExtraApi.shumeiId.length}';
  return ExtraApi.hasShumei;
}

const kRiskCookieGuide =
    '安全校验信息缺失：安卓请在「我的」重新网页登录一次；桌面请粘贴含 smidV2 的完整 Cookie';

/// 网页写操作默认开启；用户在设置关闭时点击只提示，
/// 绝不发写请求、不打开 WebView 处理页。
bool guardWebWriteUi(BuildContext context) {
  if (ExtraApi.webWriteEnabled) return true;
  showDialog<void>(
    context: context,
    builder: (ctx) => PrismAlertDialog(
      title: const Text('写操作已关闭'),
      content: const Text(ExtraApi.webWriteBlockedMsg),
      actions: [
        PrismTextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
      ],
    ),
  );
  return false;
}

void snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

// ---------- 虎扑经典表情 ----------
const hupuEmojis = <(String, String)>[
  ('滑稽', '😏'),
  ('奸笑', '😈'),
  ('捂脸', '🤦'),
  ('狗头', '🐶'),
  ('doge', '🐕'),
  ('吃瓜', '🍉'),
  ('点赞', '👍'),
  ('哭笑', '😂'),
  ('大哭', '😭'),
  ('偷笑', '🤭'),
  ('坏笑', '😼'),
  ('尴尬', '😅'),
  ('无语', '😑'),
  ('惊讶', '😲'),
  ('愤怒', '😡'),
  ('鄙视', '🙄'),
  ('害羞', '☺️'),
  ('得意', '😎'),
  ('疑问', '🤔'),
  ('汗', '💦'),
  ('晕', '😵'),
  ('吐', '🤮'),
  ('爱心', '❤️'),
  ('火', '🔥'),
  ('玫瑰', '🌹'),
  ('啤酒', '🍺'),
  ('篮球', '🏀'),
  ('足球', '⚽'),
  ('666', '6️⃣'),
  ('跪了', '🧎'),
  ('抱拳', '🙏'),
  ('握手', '🤝'),
  ('鼓掌', '👏'),
  ('加油', '💪'),
  ('睡', '😴'),
  ('钱', '💰'),
];

Future<void> showEmojiPicker(
  BuildContext context,
  TextEditingController ctrl,
) async {
  await showModalBottomSheet<void>(
    context: context,
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '虎扑表情',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6,
                mainAxisExtent: 56,
              ),
              itemCount: hupuEmojis.length,
              itemBuilder: (_, n) => PrismInkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  final marker = '[${hupuEmojis[n].$1}]';
                  final sel = ctrl.selection;
                  final text = ctrl.text;
                  if (sel.isValid) {
                    ctrl.text = text.replaceRange(sel.start, sel.end, marker);
                    ctrl.selection = TextSelection.collapsed(
                      offset: sel.start + marker.length,
                    );
                  } else {
                    ctrl.text = text + marker;
                  }
                },
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      hupuEmojis[n].$2,
                      style: const TextStyle(fontSize: 22),
                    ),
                    Text(
                      hupuEmojis[n].$1,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF868D96),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// 页面保活：PageView 滑动过渡时各板块状态/滚动位置不丢
class _KeepAlive extends StatefulWidget {
  final Widget child;
  const _KeepAlive({required this.child});
  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

// ---------- Windows 窗口大小/位置记忆（Win32 FFI，零第三方依赖） ----------
void initWindowMemory() {
  if (!Platform.isWindows) return;
  try {
    final user32 = ffi.DynamicLibrary.open('user32.dll');
    final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
    final heap = kernel32.lookupFunction<ffi.IntPtr Function(), int Function()>(
        'GetProcessHeap')();
    final heapAlloc = kernel32.lookupFunction<
        ffi.Pointer<ffi.Uint8> Function(ffi.IntPtr, ffi.Uint32, ffi.UintPtr),
        ffi.Pointer<ffi.Uint8> Function(int, int, int)>('HeapAlloc');
    ffi.Pointer<ffi.Uint8> alloc(int bytes) => heapAlloc(heap, 8, bytes);
    // 窗口类名 UTF-16
    const cls = 'FLUTTER_RUNNER_WIN32_WINDOW';
    final clsPtr = alloc((cls.length + 1) * 2).cast<ffi.Uint16>();
    for (var n = 0; n < cls.length; n++) {
      clsPtr[n] = cls.codeUnitAt(n);
    }
    final findWindow = user32.lookupFunction<
        ffi.IntPtr Function(ffi.Pointer<ffi.Uint16>, ffi.Pointer<ffi.Uint16>),
        int Function(
          ffi.Pointer<ffi.Uint16>,
          ffi.Pointer<ffi.Uint16>,
        )>('FindWindowW');
    final getRect = user32.lookupFunction<
        ffi.Int32 Function(ffi.IntPtr, ffi.Pointer<ffi.Int32>),
        int Function(int, ffi.Pointer<ffi.Int32>)>('GetWindowRect');
    final setPos = user32.lookupFunction<
        ffi.Int32 Function(
          ffi.IntPtr,
          ffi.IntPtr,
          ffi.Int32,
          ffi.Int32,
          ffi.Int32,
          ffi.Int32,
          ffi.Uint32,
        ),
        int Function(int, int, int, int, int, int, int)>('SetWindowPos');
    final isZoomed = user32.lookupFunction<ffi.Int32 Function(ffi.IntPtr),
        int Function(int)>('IsZoomed');
    final rect = alloc(16).cast<ffi.Int32>();
    int hwnd() => findWindow(clsPtr, ffi.nullptr);
    // 启动恢复
    Timer(const Duration(milliseconds: 600), () {
      final saved = Store.data['winRect'];
      final h = hwnd();
      if (h == 0 || saved is! List || saved.length != 4) return;
      final v = saved.map((e) => i(e)).toList();
      if (v[2] >= 420 && v[3] >= 360 && v[2] <= 7680 && v[3] <= 4320) {
        setPos(h, 0, v[0], v[1], v[2], v[3], 0x0004); // SWP_NOZORDER
      }
    });
    // 周期保存（最大化时不覆盖）
    List<int> last = [];
    Timer.periodic(const Duration(seconds: 2), (_) {
      final h = hwnd();
      if (h == 0 || isZoomed(h) != 0) return;
      if (getRect(h, rect) == 0) return;
      final v = [rect[0], rect[1], rect[2] - rect[0], rect[3] - rect[1]];
      if (v[2] < 420 || v[3] < 360) return;
      if (v.toString() != last.toString()) {
        last = v;
        Store.data['winRect'] = v;
        Store.save();
      }
    });
  } catch (_) {}
}


/// 正文富文本渲染：哨兵标记还原加粗/链接蓝；段落以 Q：/Q: 开头整段加粗
/// （官方新闻问答 Q 加粗、回答常规，源数据无 strong 时兜底）。
List<TextSpan> richSpans(String text, TextStyle base) {
  final spans = <TextSpan>[];
  var bold = false, link = false;
  void add(String t, bool b, bool l) {
    if (t.isEmpty) return;
    spans.add(TextSpan(
      text: t,
      style: base.copyWith(
        fontWeight: b ? FontWeight.w700 : base.fontWeight,
        color: l ? const Color(0xFF2B6CB0) : base.color,
      ),
    ));
  }

  for (final para in text.split('\n')) {
    final qBold = RegExp(r'^\s*Q\s*[:：]').hasMatch(para);
    var buf = StringBuffer();
    void flush() {
      add(buf.toString(), bold || qBold, link);
      buf = StringBuffer();
    }

    for (final ch in para.runes) {
      if (ch == 1) {
        flush();
        bold = true;
      } else if (ch == 2) {
        flush();
        bold = false;
      } else if (ch == 3) {
        flush();
        link = true;
      } else if (ch == 4) {
        flush();
        link = false;
      } else {
        buf.writeCharCode(ch);
      }
    }
    flush();
    spans.add(const TextSpan(text: '\n'));
  }
  if (spans.isNotEmpty) spans.removeLast();
  return spans;
}

Widget richText(String text, TextStyle style) => SelectableText.rich(
      TextSpan(children: richSpans(text, style)),
      style: style,
    );

// ---------- 根（侧边栏/底部栏 + 快捷键 + 保活） ----------
