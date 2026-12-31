part of '../main.dart';

const _channels = [
  ('myteam', '我的主队', ''),
  ('hot', '热榜', ''),
  ('recommend', '推荐', ''),
  ('nba', 'NBA', 'nba'),
  ('fifa', '国际足球', 'fifa'),
  ('lol', '英雄联盟', 'lol'),
  ('cba', 'CBA', 'cba'),
  ('csl', '中国足球', 'csl'),
  ('gambia', '步行街', ''),
  ('kog', '王者荣耀', 'kog'),
  ('val', '无畏契约', 'val'),
  ('pubg', '绝地求生', 'pubg'),
  ('digital', '数码', 'digital'),
  ('games', '游戏', 'games'),
  ('epl', '英超', 'epl'),
  ('chlg', '欧冠', 'chlg'),
  ('ai', 'AI工坊', 'ai'),
];
const _defaultChannelIds = [
  'myteam',
  'hot',
  'recommend',
  'nba',
  'fifa',
  'lol',
  'cba',
  'csl',
  'gambia',
  'kog',
  'val',
  'pubg',
  'digital',
  'games',
];
const _coreChannelIds = {'myteam', 'hot', 'recommend', 'nba'};

/// 频道顺序/显隐（本地保存，频道管理页维护）
List<(String, String, String)> visibleChannels() {
  final order = List<String>.from(Store.data['channelOrder'] ?? []);
  final hidden = List<String>.from(Store.data['channelHidden'] ?? []);
  final byId = {for (final c in _channels) c.$1: c};
  final ids = <String>[];
  for (final id in order) {
    if (byId.containsKey(id) && !ids.contains(id)) ids.add(id);
  }
  for (final id in _defaultChannelIds) {
    if (!ids.contains(id)) ids.add(id);
  }
  // 可选频道默认隐藏，除非已在 order 中且未隐藏
  final result = ids
      .where(
        (id) =>
            !hidden.contains(id) &&
            (_defaultChannelIds.contains(id) || order.contains(id)),
      )
      .map((id) => byId[id]!)
      .toList();
  final list = result.isEmpty
      ? _defaultChannelIds.map((id) => byId[id]!).toList()
      : result;
  // 我的主队固定频道条第一位（用户批准排版），不受频道管理顺序影响
  list.removeWhere((c) => c.$1 == 'myteam');
  return [byId['myteam']!, ...list];
}

const _channelTag = {
  'nba': 'nba',
  'cba': 'cba',
  'fifa': 'epl',
  'epl': 'epl',
  'chlg': 'chlg',
  'lol': 'lol',
  'kog': 'kog',
  'val': 'val',
  'pubg': 'pubg',
};


class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _ch = 2;
  List<(String, String, String)> get _chs => visibleChannels();
  late final PageController _pageCtrl;
  final _feedKeys = <String, GlobalKey<_ChannelFeedState>>{};

  @override
  void initState() {
    super.initState();
    final defId = Store.data['defaultChannel'] as String? ?? 'nba';
    var idx = _chs.indexWhere((c) => c.$1 == defId);
    if (idx < 0) idx = _chs.indexWhere((c) => c.$1 == 'nba');
    if (idx >= 0) _ch = idx;
    _pageCtrl = PageController(initialPage: _ch);
    // 标签进度由 PageView 实际位置连续驱动：切页中途 _ch 变更时
    // page-_ch 同步反向跳变，selected+prog 恒连续，下划线不闪跳。
    _pageCtrl.addListener(() {
      if (!_pageCtrl.hasClients || _pageCtrl.page == null) return;
      tabSwipeProgress.value = (_pageCtrl.page! - _ch).clamp(-1.0, 1.0);
    });
  }

  @override
  void dispose() {
    tabSwipeProgress.value = 0;
    _pageCtrl.dispose();
    super.dispose();
  }

  void _switchChannel(int n) {
    if (n < 0 || n >= _chs.length || n == _ch) return;
    _pageCtrl.animateToPage(n,
        duration: const Duration(milliseconds: 280), curve: kMotionCurve);
  }

  void _reloadCurrent() {
    final id = _chs[_ch.clamp(0, _chs.length - 1)].$1;
    _feedKeys[id]?.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final chs = _chs;
    _ch = _ch.clamp(0, chs.length - 1);
    return PrismScaffold(
      appBar: topBar(
        context,
        '首页',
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
            icon: const Icon(Icons.menu),
            tooltip: '频道管理',
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ChannelManagePage()),
              );
              if (!mounted) return;
              setState(() => _ch = _ch.clamp(0, _chs.length - 1));
              if (_pageCtrl.hasClients &&
                  (_pageCtrl.page?.round() ?? _ch) != _ch) {
                _pageCtrl.jumpToPage(_ch);
              }
              _reloadCurrent();
            },
          ),
          PrismIconButton(
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SearchPage()),
            ),
          ),
          PrismIconButton(icon: const Icon(Icons.refresh), onPressed: _reloadCurrent),
        ],
      ),
      body: Column(
        children: [
          officialTabs(
            labels: chs.map((c) => c.$2).toList(),
            selected: _ch,
            onDoubleTapSelected: _reloadCurrent,
            onTap: _switchChannel,
          ),
          Expanded(
            // 真 PageView：拖动时相邻页已渲染跟随，allowImplicitScrolling
            // 预加载相邻频道；每页 AutomaticKeepAlive 保活，滑回不空白、
            // 不重载、滚动位置保留。
            child: PageView.builder(
              controller: _pageCtrl,
              allowImplicitScrolling: true,
              itemCount: chs.length,
              onPageChanged: (n) {
                setState(() => _ch = n);
                if (_pageCtrl.hasClients && _pageCtrl.page != null) {
                  tabSwipeProgress.value =
                      (_pageCtrl.page! - _ch).clamp(-1.0, 1.0);
                }
              },
              itemBuilder: (_, n) {
                final ch = chs[n];
                return _ChannelFeed(
                  key: _feedKeys.putIfAbsent(
                      ch.$1, () => GlobalKey<_ChannelFeedState>()),
                  channel: ch,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 单频道资讯页：独立状态 + 保活，首页左右滑相邻页预渲染、滑回不丢。
class _ChannelFeed extends StatefulWidget {
  final (String, String, String) channel;
  const _ChannelFeed({super.key, required this.channel});
  @override
  State<_ChannelFeed> createState() => _ChannelFeedState();
}

class _ChannelFeedState extends State<_ChannelFeed>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  int _myTeamIdx = 0;
  List<Post> _posts = [];
  List<MatchItem> _matches = [];
  String _matchDay = '';
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _preCount = 0;
  Object? _error;
  int _gen = 0;
  final _scroll = ScrollController();
  bool _atTop = true;
  Timer? _liveTimer;

  (String, List<MatchItem>) _pickMatchDay(
    List<(String, List<MatchItem>)> days,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    for (final (label, matches) in days) {
      final d = DateTime.tryParse(matches.first.date);
      if (d == null) continue;
      final day = DateTime(d.year, d.month, d.day);
      if (!day.isBefore(today)) return (label, matches);
    }
    return days.isEmpty ? ('', const []) : days.last;
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _liveTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (!_matches.any((m) => m.live)) return;
      final mt = _channelTag[widget.channel.$1];
      if (mt == null) return;
      try {
        final days = await HupuApi.schedule(mt);
        if (mounted) {
          final (label, matches) = _pickMatchDay(days);
          setState(() {
            _matchDay = label;
            _matches = matches;
          });
        }
      } catch (_) {}
    });
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final atTop = _scroll.offset <= 4;
      if (atTop != _atTop && mounted) setState(() => _atTop = atTop);
    });
    _load();
  }

  void reload() => _load();

  Future<List<Post>> _fetchPage(String id, String tag, int preCount) async {
    switch (id) {
      case 'myteam':
        final teams = myTeams();
        if (teams.isEmpty) return <Post>[];
        final team = teams[_myTeamIdx.clamp(0, teams.length - 1)];
        return myTeamNews(team, page: preCount ~/ 20 + 1);
      case 'hot':
        return preCount == 0 ? HupuApi.hot() : Future.value(<Post>[]);
      case 'recommend':
        if (preCount == 0) return HupuApi.homeFeed();
        final pages = await Future.wait([
          for (final t in ['nba', 'fifa', 'lol', 'cba', 'kog', 'digital'])
            HupuApi.news(t, preCount: preCount).catchError((_) => <Post>[]),
        ]);
        final out = <Post>[];
        for (var i = 0; i < 8; i++) {
          for (final page in pages) {
            if (i < page.length) out.add(page[i]);
          }
        }
        return out;
      case 'gambia':
        final (posts, _) = await HupuApi.walkingStreet(
          page: preCount ~/ 10 + 1,
        );
        return posts;
      default:
        return HupuApi.news(tag, preCount: preCount);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    final gen = _gen;
    final (id, _, tag) = widget.channel;
    try {
      final next = _preCount + 20;
      final more = await _fetchPage(id, tag, next);
      if (!mounted || gen != _gen) return;
      final seen = _posts.map((e) => e.tid).toSet();
      final fresh = more.where((e) => seen.add(e.tid)).toList();
      setState(() {
        _posts = [..._posts, ...fresh];
        _preCount = next;
        _hasMore = fresh.isNotEmpty && more.length >= 6;
        _loadingMore = false;
      });
      for (final post in fresh.take(10)) {
        if (post.img.isNotEmpty) {
          precacheImage(NetImageProvider(post.img), context).catchError((_) {});
        }
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _load() async {
    final gen = ++_gen;
    // 已有内容刷新时保留旧列表，不闪骨架/空白
    setState(() {
      _loading = _posts.isEmpty;
      if (_posts.isEmpty) _error = null;
      _preCount = 0;
      _hasMore = true;
    });
    final (id, _, tag) = widget.channel;
    try {
      final posts = await _fetchPage(id, tag, 0);
      var matches = <MatchItem>[];
      var matchDay = '';
      final mt = _channelTag[id];
      if (mt != null) {
        try {
          final days = await HupuApi.schedule(mt);
          (matchDay, matches) = _pickMatchDay(days);
        } catch (_) {}
      }
      if (!mounted || gen != _gen) return;
      for (final p in posts.take(10)) {
        if (p.img.isNotEmpty) {
          precacheImage(NetImageProvider(p.img), context).catchError((_) {});
        }
      }
      setState(() {
        _posts = posts;
        _matches = matches;
        _matchDay = matchDay;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted && gen == _gen) {
        setState(() {
          if (_posts.isEmpty) _error = e;
          _loading = false;
        });
      }
    }
  }

  Widget _myTeamBar(BuildContext context) {
    final teams = myTeams();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          for (var i = 0; i < teams.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                avatar: teams[i]['logo']!.isEmpty
                    ? null
                    : PrismAvatar(
                        backgroundImage: NetImageProvider(teams[i]['logo']!),
                        backgroundColor: Colors.transparent,
                      ),
                label: Text(teams[i]['name']!),
                selected: i == _myTeamIdx.clamp(0, teams.length - 1),
                selectedColor: const Color(kRed),
                labelStyle: TextStyle(
                  color: i == _myTeamIdx.clamp(0, teams.length - 1)
                      ? Colors.white
                      : (dark ? Colors.white70 : Colors.black87),
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) {
                  setState(() => _myTeamIdx = i);
                  _load();
                },
              ),
            ),
          ActionChip(
            avatar: const Icon(Icons.add, size: 16),
            label: const Text('选主队'),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyTeamPickPage()),
              );
              if (mounted) {
                setState(() => _myTeamIdx = 0);
                _load();
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _myTeamGuide(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.sports_basketball,
                  size: 48, color: Color(kRed)),
              const SizedBox(height: 16),
              const Text('还没有选择主队',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('选好后这里只显示主队相关新闻，篮球足球都可多选',
                  textAlign: TextAlign.center),
              const SizedBox(height: 20),
              PrismFilledButton(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const MyTeamPickPage()),
                  );
                  if (mounted) _load();
                },
                child: const Text('去选主队'),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final (id, name, _) = widget.channel;
    return Column(
      children: [
        if (id == 'myteam') _myTeamBar(context),
        if (_matches.isNotEmpty)
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            height: _atTop ? 104 : 0,
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF050505)
                  : Colors.white,
            ),
            child: OverflowBox(
              alignment: Alignment.topCenter,
              maxHeight: 104,
              child: Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: SizedBox(
                  height: 96,
                  child: Row(
                    children: [
                      PrismInkWell(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SchedulePage(
                              _channelTag[id] ?? 'nba',
                              title: '$name赛程',
                            ),
                          ),
                        ),
                        child: SizedBox(
                          width: 58,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.calendar_month_outlined,
                                color: Color(kRed),
                                size: 22,
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                '赛程',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Color(kRed),
                                ),
                              ),
                              if (_matchDay.isNotEmpty)
                                Text(
                                  _matchDay.split(' ').first,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFF868D96),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        width: 0.5,
                        margin: const EdgeInsets.symmetric(vertical: 10),
                        color: const Color(0xFFE9EAED),
                      ),
                      Expanded(
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          itemCount: _matches.length,
                          itemBuilder: (_, n) =>
                              MatchCard(_matches[n], compact: true),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: _loading
              ? skeletonList()
              : _error != null
                  ? errorRetry(_error!, _load)
                  : _posts.isEmpty
                      ? (id == 'myteam' && myTeams().isEmpty
                          ? _myTeamGuide(context)
                          : errorRetry('该频道暂无内容', _load))
                      : PrismRefresh(
                          onRefresh: _load,
                          color: const Color(kRed),
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (n) {
                              if (n.metrics.pixels >
                                  n.metrics.maxScrollExtent - 1400) {
                                _loadMore();
                              }
                              return false;
                            },
                            child: postFeed(
                              _posts,
                              controller: _scroll,
                              footer: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Center(
                                  child: _loadingMore
                                      ? const PrismProgress()
                                      : Text(_hasMore ? '上滑加载更多' : '没有更多了'),
                                ),
                              ),
                            ),
                          ),
                        ),
        ),
      ],
    );
  }
}

/// 全部赛程（赛程条左侧按钮点进，按日期分组）
class SchedulePage extends StatefulWidget {
  final String tag;
  final String title;
  const SchedulePage(this.tag, {super.key, this.title = '全部赛程'});
  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  List<(String, List<MatchItem>)> _days = [];
  bool _loading = true;
  Object? _error;
  final _scroll = ScrollController();
  final _targetKey = GlobalKey();
  int _targetDay = 0;
  bool _located = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // 下拉刷新时保留现有列表与滚动位置，不闪骨架屏、不丢定位
    if (_days.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final days = await HupuApi.schedule(widget.tag);
      if (!mounted) return;
      // 全部赛程按时间顺序排（过去→未来），打开时定位到当天，
      // 当天没比赛定位下一个比赛日；上滑可看以前、下滑看以后。
      // 旧版把过去比赛轮转到列表最底部，要滑过全部未来比赛才看得到，
      // 等于看不了以前的比赛。
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      var target = days.indexWhere((d) {
        final t = d.$2.first.startTime;
        if (t == null) return false;
        return !DateTime(t.year, t.month, t.day).isBefore(today);
      });
      if (target < 0) target = days.isEmpty ? 0 : days.length - 1;
      setState(() {
        _days = days;
        _targetDay = target;
        _loading = false;
      });
      if (!_located) {
        _located = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _jumpToTarget(animate: false);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (_days.isEmpty) _error = e;
          _loading = false;
        });
      }
    }
  }

  void _jumpToTarget({bool animate = true}) {
    final ctx = _targetKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0,
      duration: animate ? const Duration(milliseconds: 350) : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(
          context,
          widget.title,
          actions: [
            if (!_loading && _days.isNotEmpty)
              PrismTextButton(
                onPressed: () => _jumpToTarget(),
                child: const Text('今天'),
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
                    // 全部行一次建好，定位锚点才找得到（builder 懒加载时
                    // 屏幕外的当天分组根本没建，无法 ensureVisible）。
                    child: SingleChildScrollView(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      padding: const EdgeInsets.only(bottom: 40),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_days.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(32),
                              child: Center(child: Text('暂无赛程')),
                            ),
                          for (var n = 0; n < _days.length; n++) ...[
                            KeyedSubtree(
                              key: n == _targetDay ? _targetKey : null,
                              child: sectionTitle(_days[n].$1),
                            ),
                            ..._days[n].$2.map((m) => MatchCard(m)),
                          ],
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }
}

class MatchCard extends StatelessWidget {
  final MatchItem match;
  final bool compact;
  const MatchCard(this.match, {super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final sides = match.sides.take(2).toList();
    final scores =
        sides.map((e) => int.tryParse(e['score'] ?? '') ?? -1).toList();
    bool isWin(int idx) =>
        scores.length == 2 && scores[idx] > scores[1 - idx] && scores[idx] >= 0;

    // 小卡布局重做：定宽定高、队名弹性省略、比分定宽右对齐、头部单行省略，
    // 任何队名/赛事名长度都不会溢出（根源修复，不再微调字号）。
    if (compact) {
      return PrismCard(
        margin: const EdgeInsets.fromLTRB(4, 0, 4, 6),
        child: PrismInkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => MatchPage(match)),
          ),
          child: SizedBox(
            width: 192,
            height: 88,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 8, 11, 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 15,
                    child: Row(
                      children: [
                        if (match.live) ...[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: Color(kRed),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],
                        Expanded(
                          child: Text(
                            () {
                              final t = match.startTime;
                              if (t == null) {
                                return '${match.competition} · ${match.statusDesc}';
                              }
                              const wk = [
                                '周一',
                                '周二',
                                '周三',
                                '周四',
                                '周五',
                                '周六',
                                '周日'
                              ];
                              String two(int v) => v.toString().padLeft(2, '0');
                              final hasTime = match.startTimeStamp > 0 ||
                                  t.hour != 0 ||
                                  t.minute != 0;
                              return '${t.month}月${t.day}日 ${wk[t.weekday - 1]}'
                                  '${hasTime ? ' ${two(t.hour)}:${two(t.minute)}' : ''}';
                            }(),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.15,
                              fontWeight: FontWeight.w600,
                              color: match.live
                                  ? const Color(kRed)
                                  : const Color(0xFF868D96),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          match.statusDesc,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.15,
                            fontWeight:
                                match.live ? FontWeight.w700 : FontWeight.w400,
                            color: match.live
                                ? const Color(kRed)
                                : const Color(0xFF868D96),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  for (var idx = 0; idx < sides.length; idx++)
                    SizedBox(
                      height: 24,
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: netImg(
                              sides[idx]['logo']!,
                              w: 19,
                              h: 19,
                              fit: BoxFit.contain,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              sides[idx]['name']!,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.15,
                                fontWeight: isWin(idx)
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 38,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                (sides[idx]['score'] ?? '').isEmpty
                                    ? '–'
                                    : sides[idx]['score']!,
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 1.15,
                                  fontWeight: FontWeight.w800,
                                  color: isWin(idx)
                                      ? const Color(kRed)
                                      : (Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? const Color(0xFFC9CDD3)
                                          : const Color(0xFF4A5058)),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget sideRow(int idx) {
      final side = sides[idx];
      final win = isWin(idx);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: netImg(side['logo']!, w: 22, h: 22, fit: BoxFit.contain),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                side['name']!,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: win ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            if ((side['seriesScore'] ?? '').isNotEmpty &&
                side['seriesScore'] != '0')
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '系列赛 ${side['seriesScore']}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF868D96),
                  ),
                ),
              ),
            Text(
              side['score']!,
              maxLines: 1,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                // 白卡上胜方红、负方深灰，两队都可读（深色卡负方浅灰）
                color: win
                    ? const Color(kRed)
                    : (Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFFC9CDD3)
                        : const Color(0xFF4A5058)),
              ),
            ),
          ],
        ),
      );
    }

    return PrismCard(
      child: PrismInkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => MatchPage(match)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (match.live) ...[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(kRed),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Expanded(
                    child: Text(
                      '${match.competition} · ${match.statusDesc}${match.date.isNotEmpty ? ' · ${match.date}' : ''}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            match.live ? FontWeight.w700 : FontWeight.w400,
                        color: match.live
                            ? const Color(kRed)
                            : const Color(0xFF868D96),
                      ),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: Color(0xFFC3C7CE),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              for (var idx = 0; idx < sides.length; idx++) sideRow(idx),
              if (match.scoreCountText.isNotEmpty || match.topName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      if (match.scoreCountText.isNotEmpty)
                        Text(
                          match.scoreCountText,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.2,
                            color: Color(0xFF868D96),
                          ),
                        ),
                      if (match.scoreCountText.isNotEmpty &&
                          match.topName.isNotEmpty)
                        const SizedBox(width: 10),
                      if (match.topName.isNotEmpty)
                        Expanded(
                          child: Text(
                            '★ ${match.topName} ${match.topNum}',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.2,
                              color: Color(kRed),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- 发现 ----------
