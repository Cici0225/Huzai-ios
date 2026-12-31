part of '../main.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key});
  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  List<(String, List<Zone>)> _cats = [];
  bool _loading = true;
  Object? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final cats = await HupuApi.zones();
      if (mounted) {
        setState(() {
          _cats = cats;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final followed =
        (Store.data['followedZones'] as List? ?? []).map((e) => m(e)).toList();
    return PrismScaffold(
      appBar: topBar(
        context,
        '发现',
        actions: [
          PrismIconButton(
            icon: const Icon(Icons.leaderboard_outlined),
            tooltip: '联赛榜单',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const StandingsPage()),
            ),
          ),
          PrismIconButton(
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SearchPage()),
            ),
          ),
        ],
      ),
      body: _loading
          ? skeletonList()
          : _error != null
              ? errorRetry(_error!, _load)
              : PrismRefresh(
                  onRefresh: _load,
                  color: const Color(kRed),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.only(bottom: 112),
                    children: [
                      sectionTitle('我的关注'),
                      if (followed.isEmpty)
                        PrismCard(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.favorite_border,
                                  size: 20,
                                  color: Color(kRed),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '暂无关注专区，进入专区点「关注」后显示在这里',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? const Color(0xFFB9B9BE)
                                          : const Color(0xFF7C828B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        _zoneGrid(
                          followed
                              .map(
                                (z) => Zone(
                                  i(z['id']),
                                  s(z['name']),
                                  s(z['logo']),
                                  s(z['count']),
                                ),
                              )
                              .toList(),
                        ),
                      for (final (name, zones) in _cats) ...[
                        sectionTitle(name),
                        _zoneGrid(zones),
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _zoneGrid(List<Zone> zones) => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 320,
          mainAxisExtent: 88,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
        ),
        itemCount: zones.length,
        itemBuilder: (_, n) {
          final z = zones[n];
          // 白卡小图标样式（图二）：白/深卡底，左侧小图标完整显示，
          // 右侧名称深字 + 帖子数灰字，不再铺满封面。
          final dark = Theme.of(context).brightness == Brightness.dark;
          return PrismCard(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: PrismInkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ZonePage(z)),
              ).then((_) {
                if (mounted) setState(() {});
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: netImg(z.logo, w: 52, h: 52, fit: BoxFit.contain),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            z.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color:
                                  dark ? Colors.white : const Color(0xFF191919),
                            ),
                          ),
                          if (z.count.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              z.count,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: dark
                                    ? const Color(0xFFB9B9BE)
                                    : const Color(0xFF8A9099),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}

class ZonePage extends StatefulWidget {
  final Zone zone;
  const ZonePage(this.zone, {super.key});
  @override
  State<ZonePage> createState() => _ZonePageState();
}

class _ZonePageState extends State<ZonePage> {
  static const _tabs = ['最新回复', '最新发布', '24小时榜', '精华'];
  int _tab = 0;
  Map<String, String> _info = {};
  List<Post> _posts = [];
  bool _loading = true;
  bool _loadingMore = false;
  String _cursor = '';
  Object? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || _cursor.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final (_, posts, cursor) = await HupuApi.zonePosts(
        widget.zone.topicId,
        cursor: _cursor,
        sort: _tab == 1
            ? 'post'
            : _tab == 2
                ? 'hot'
                : 'reply',
      );
      if (!mounted) return;
      final seen = _posts.map((e) => e.tid).toSet();
      setState(() {
        _posts = [..._posts, ...posts.where((e) => seen.add(e.tid))];
        _cursor = cursor;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final (info, posts, cursor) = await HupuApi.zonePosts(
        widget.zone.topicId,
        sort: _tab == 1
            ? 'post'
            : _tab == 2
                ? 'hot'
                : 'reply',
      );
      if (mounted) {
        setState(() {
          if (info.isNotEmpty) _info = info;
          _posts = posts;
          _cursor = cursor;
          _loading = false;
        });
        // 精华筛完为空自动往后翻（最多 3 页）
        var guard = 0;
        while (_tab == 3 &&
            _posts.where((x) => x.recommend >= 20).isEmpty &&
            _cursor.isNotEmpty &&
            guard++ < 3) {
          await _loadMore();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  bool get _followed => (Store.data['followedZones'] as List? ?? []).any(
        (e) => i(m(e)['id']) == widget.zone.topicId,
      );

  void _toggleFollow() {
    final list = List.of(Store.data['followedZones'] as List? ?? []);
    if (_followed) {
      list.removeWhere((e) => i(m(e)['id']) == widget.zone.topicId);
    } else {
      list.add({
        'id': widget.zone.topicId,
        'name': widget.zone.name,
        'logo': widget.zone.logo,
        'count': widget.zone.count,
      });
    }
    Store.data['followedZones'] = list;
    Store.save();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(context, _info['name'] ?? widget.zone.name),
        floatingActionButton: PrismFab.extended(
          backgroundColor: const Color(kRed),
          foregroundColor: Colors.white,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('发帖'),
          onPressed: () async {
            final tid = await Navigator.push<String>(
              context,
              MaterialPageRoute(
                builder: (_) => NewPostPage(
                  topicId: widget.zone.topicId,
                  zoneName: _info['name'] ?? widget.zone.name,
                ),
              ),
            );
            if (tid != null && tid.isNotEmpty && mounted) _load();
          },
        ),
        body: _loading
            ? skeletonList()
            : _error != null
                ? errorRetry(_error!, _load)
                : PrismRefresh(
                    onRefresh: _load,
                    color: const Color(kRed),
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (n.metrics.pixels >
                            n.metrics.maxScrollExtent - 600) {
                          _loadMore();
                        }
                        return false;
                      },
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        padding: const EdgeInsets.only(bottom: 112),
                        children: [
                          // 专区官方头部：白底通栏
                          Container(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                    ? const Color(0xFF050505)
                                    : Colors.white,
                            margin: const EdgeInsets.only(bottom: 8),
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 18, 16, 18),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: netImg(
                                      _info['logo'] ?? widget.zone.logo,
                                      w: 64,
                                      h: 64,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _info['name'] ?? widget.zone.name,
                                          style: const TextStyle(
                                            fontSize: 19,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        if ((_info['desc'] ?? '').isNotEmpty)
                                          Text(
                                            _info['desc']!,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF868D96),
                                            ),
                                          ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '关注 ${_info['followed'] ?? ''} · 帖子 ${_info['threads'] ?? ''}',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: Color(0xFF868D96),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  PrismFilledButton(
                                    style: PrismFilledButton.styleFrom(
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                      backgroundColor: _followed
                                          ? const Color(0xFFB8BCC4)
                                          : const Color(kRed),
                                    ),
                                    onPressed: _toggleFollow,
                                    child: Text(_followed ? '已关注' : '关注'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          officialTabs(
                            labels: _tabs,
                            selected: _tab,
                            expand: true,
                            onTap: (n) {
                              if (n == _tab) return;
                              setState(() {
                                _tab = n;
                                _posts = [];
                                _cursor = '';
                              });
                              _load();
                            },
                          ),
                          const SizedBox(height: 8),
                          Builder(
                            builder: (ctx) {
                              final list = _tab == 3
                                  ? _posts
                                      .where((x) => x.recommend >= 20)
                                      .toList()
                                  : _posts;
                              final cols = feedCols(
                                MediaQuery.sizeOf(ctx).width,
                              );
                              if (cols == 1) {
                                return Column(
                                  children:
                                      list.map((p) => PostCard(p)).toList(),
                                );
                              }
                              return GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  mainAxisExtent: 132 *
                                      MediaQuery.textScalerOf(context).scale(1),
                                  crossAxisSpacing: 2,
                                  mainAxisSpacing: 2,
                                ),
                                itemCount: list.length,
                                itemBuilder: (_, n) =>
                                    PostCard(list[n], fill: true),
                              );
                            },
                          ),
                          if (_tab == 3 &&
                              _posts.where((x) => x.recommend >= 20).isEmpty &&
                              !_loading)
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(child: Text('暂无精华帖（推荐 ≥ 20）')),
                            ),
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: Center(
                              child: _loadingMore
                                  ? const PrismProgress()
                                  : Text(_cursor.isEmpty ? '没有更多了' : '上滑加载更多'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }
}

// ---------- 评分 ----------
const _tags = [
  ('nba', 'NBA'),
  ('cba', 'CBA'),
  ('epl', '英超'),
  ('chlg', '欧冠'),
  ('worldcup', '世界杯'),
  ('asiacup', '男篮亚洲杯'),
  ('lol', '英雄联盟'),
  ('lpl', 'LPL'),
  ('lck', 'LCK'),
  ('kog', '王者荣耀'),
  ('pubg', '绝地求生'),
  ('tennis', '网球'),
  ('wnba', 'WNBA'),
  ('cuba', 'CUBA'),
  ('val', '无畏契约'),
  ('cs2', 'CS2'),
];

class ScorePage extends StatefulWidget {
  const ScorePage({super.key});
  @override
  State<ScorePage> createState() => _ScorePageState();
}

class _ScorePageState extends State<ScorePage> {
  int _tag = 0;
  List<(String, List<MatchItem>)> _days = [];
  bool _loading = true;
  Object? _error;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _load();
    // 直播比分 30 秒自动刷新
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_days.any((d) => d.$2.any((m) => m.live))) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final days = await HupuApi.schedule(_tags[_tag].$1);
      if (mounted) {
        setState(() {
          _days = days;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      appBar: topBar(
        context,
        '评分',
        actions: [
          PrismIconButton(
            icon: const Icon(Icons.leaderboard_outlined),
            tooltip: '联赛榜单',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => StandingsPage(initialLeague: _tags[_tag].$1),
              ),
            ),
          ),
          PrismIconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          officialTabs(
            labels: _tags.map((t) => t.$2).toList(),
            selected: _tag,
            onDoubleTapSelected: _load,
            onTap: (n) {
              if (n != _tag) {
                setState(() => _tag = n);
                _load();
              }
            },
          ),
          Expanded(
            child: TabSwipe(
              onPrev: () {
                if (_tag > 0) {
                  setState(() => _tag--);
                  _load();
                }
              },
              onNext: () {
                if (_tag < _tags.length - 1) {
                  setState(() => _tag++);
                  _load();
                }
              },
              child: _loading
                  ? skeletonList()
                  : _error != null
                      ? errorRetry(_error!, _load)
                      : PrismRefresh(
                          onRefresh: _load,
                          color: const Color(kRed),
                          child: Builder(
                            builder: (_) {
                              final rows = <Widget>[];
                              // 优先当天比赛，没有则上一个比赛日：
                              // 只留今天及以前并倒序，首组即目标比赛日。
                              final now = DateTime.now();
                              final today =
                                  DateTime(now.year, now.month, now.day);
                              final past = _days
                                  .where((d) {
                                    final t = d.$2.first.startTime;
                                    if (t == null) return false;
                                    return !DateTime(
                                      t.year,
                                      t.month,
                                      t.day,
                                    ).isAfter(today);
                                  })
                                  .toList()
                                  .reversed;
                              for (final (label, matches) in past) {
                                rows.add(sectionTitle(label));
                                rows.add(
                                  LayoutBuilder(
                                    builder: (_, c) {
                                      final cols = c.maxWidth >= 820 ? 2 : 1;
                                      if (cols == 1) {
                                        return Column(
                                          children: matches
                                              .map((m) => MatchCard(m))
                                              .toList(),
                                        );
                                      }
                                      return GridView.builder(
                                        shrinkWrap: true,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                        ),
                                        gridDelegate:
                                            SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: cols,
                                          // 卡片自然高约 138（含边距），
                                          // 旧值 124 截断底部红字并与下行重叠；
                                          // 随字体大小设置等比放大。
                                          mainAxisExtent: 146 *
                                              MediaQuery.textScalerOf(context)
                                                  .scale(1),
                                          crossAxisSpacing: 2,
                                          mainAxisSpacing: 2,
                                        ),
                                        itemCount: matches.length,
                                        itemBuilder: (_, n) =>
                                            MatchCard(matches[n]),
                                      );
                                    },
                                  ),
                                );
                              }
                              if (rows.isEmpty) {
                                rows.add(
                                  const Padding(
                                    padding: EdgeInsets.all(32),
                                    child: Center(child: Text('暂无赛程')),
                                  ),
                                );
                              }
                              return ListView.builder(
                                cacheExtent: 800,
                                physics: const AlwaysScrollableScrollPhysics(
                                  parent: BouncingScrollPhysics(),
                                ),
                                padding: const EdgeInsets.only(bottom: 112),
                                itemCount: rows.length,
                                itemBuilder: (_, n) => rows[n],
                              );
                            },
                          ),
                        ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- 比赛详情 / 评分条目 / 球员 ----------
Widget sectionTitle(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 16,
            decoration: BoxDecoration(
              color: const Color(kRed),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

Widget dataTable(
  List<String> headers,
  List<List<String>> rows, {
  void Function(int)? onRowTap,
  double firstWidth = 92,
}) {
  if (headers.isEmpty || rows.isEmpty) {
    return const Padding(
      padding: EdgeInsets.all(20),
      child: Center(child: Text('暂无数据')),
    );
  }
  return PrismCard(
    child: Builder(
      builder: (context) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        return LayoutBuilder(
          builder: (_, c) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: c.maxWidth),
              child: DataTable(
                showCheckboxColumn: false,
                headingRowHeight: 34,
                dataRowMinHeight: 36,
                dataRowMaxHeight: 42,
                columnSpacing: 16,
                horizontalMargin: 14,
                dividerThickness: 0.5,
                headingRowColor: WidgetStateProperty.all(
                  dark ? const Color(0xFF17171A) : const Color(0xFFF4F5F7),
                ),
                columns: [
                  for (final h in headers)
                    DataColumn(
                      label: Text(
                        h,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
                rows: [
                  for (var r = 0; r < rows.length; r++)
                    DataRow(
                      color: WidgetStateProperty.all(
                        r.isOdd
                            ? (dark
                                ? const Color(0xFF232326)
                                : const Color(0xFFFAFAFB))
                            : (dark ? const Color(0xFF0D0D0F) : Colors.white),
                      ),
                      onSelectChanged:
                          onRowTap == null ? null : (_) => onRowTap(r),
                      cells: [
                        for (var c = 0; c < headers.length; c++)
                          DataCell(
                            SizedBox(
                              width: c == 0 ? firstWidth : null,
                              child: Text(
                                c < rows[r].length ? rows[r][c] : '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: c == 0 || headers[c] == '得分'
                                      ? FontWeight.w700
                                      : FontWeight.normal,
                                  color: headers[c] == '得分'
                                      ? const Color(kRed)
                                      : null,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}


/// 官方统计球衣号图标轮廓（首发橙/替补浅蓝灰）
class _JerseyClipper extends CustomClipper<Path> {
  const _JerseyClipper();
  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    return Path()
      ..moveTo(w * 0.28, 0)
      ..quadraticBezierTo(w * 0.5, h * 0.28, w * 0.72, 0)
      ..lineTo(w, h * 0.18)
      ..lineTo(w * 0.86, h * 0.42)
      ..lineTo(w * 0.86, h)
      ..lineTo(w * 0.14, h)
      ..lineTo(w * 0.14, h * 0.42)
      ..lineTo(0, h * 0.18)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

