part of '../main.dart';

class UserPage extends StatefulWidget {
  final String uid;
  final String name;
  final String avatar;
  final int initialTab;
  const UserPage(this.uid,
      {super.key, this.name = '', this.avatar = '', this.initialTab = 0});
  @override
  State<UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<UserPage> {
  Map<String, String> _profile = {};
  List<Post> _posts = [];
  List<Map<String, String>> _replies = [];
  late int _tab = widget.initialTab;
  bool _loading = true;
  bool _loadingMore = false;
  String _next = '';
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (more) {
      if (_loadingMore || _next.isEmpty) return;
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
        _next = '0';
      });
    }
    try {
      final d = await HupuApi.userSpace(
        widget.uid,
        tab: _tab,
        maxTime: more ? _next : '0',
      );
      if (!mounted) return;
      setState(() {
        _profile = m(d['profile']).map((k, v) => MapEntry(k, s(v)));
        final posts = (d['posts'] as List).cast<Post>();
        final replies = (d['replies'] as List).cast<Map<String, String>>();
        if (more) {
          final seen = _posts.map((e) => e.tid).toSet();
          _posts = [..._posts, ...posts.where((e) => seen.add(e.tid))];
          _replies = [..._replies, ...replies];
        } else {
          _posts = posts;
          _replies = replies;
        }
        _next = s(d['next']);
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = more ? null : e;
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    Widget stat(String label, String value) => Expanded(
          child: Column(
            children: [
              Text(
                value.isEmpty ? '0' : value,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(
                label,
                style: const TextStyle(fontSize: 11, color: Color(0xFF868D96)),
              ),
            ],
          ),
        );
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(context, '个人中心'),
        body: _loading
            ? skeletonList()
            : _error != null
                ? errorRetry(_error!, _load)
                : NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.metrics.pixels > n.metrics.maxScrollExtent - 600) {
                        _load(more: true);
                      }
                      return false;
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      padding: const EdgeInsets.only(bottom: 112),
                      children: [
                        PrismCard(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(34),
                                      child: netImg(
                                        (p['avatar'] ?? '').isEmpty
                                            ? widget.avatar
                                            : p['avatar']!,
                                        w: 68,
                                        h: 68,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  (p['name'] ?? '').isEmpty
                                                      ? widget.name
                                                      : p['name']!,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 19,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              if ((p['level'] ?? '').isNotEmpty)
                                                Container(
                                                  margin: const EdgeInsets.only(
                                                    left: 8,
                                                  ),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 6,
                                                    vertical: 1,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: Colors.orange
                                                        .withValues(
                                                      alpha: .15,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                  ),
                                                  child: Text(
                                                    p['level']!,
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: Colors.orange,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                          Text(
                                            'ID ${widget.uid}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF868D96),
                                            ),
                                          ),
                                          Text(
                                            [
                                              p['location'] ?? '',
                                              p['reg'] ?? ''
                                            ]
                                                .where((e) => e.isNotEmpty)
                                                .join(' · '),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF868D96),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    stat('关注', p['follow'] ?? ''),
                                    stat('粉丝', p['fans'] ?? ''),
                                    stat('发帖', p['posts'] ?? ''),
                                    stat('回帖', p['replies'] ?? ''),
                                    stat('被推荐', p['recommend'] ?? ''),
                                    stat('被点亮', p['lights'] ?? ''),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                          child: SegmentedButton<int>(
                            segments: const [
                              ButtonSegment(value: 0, label: Text('帖子')),
                              ButtonSegment(value: 1, label: Text('回复')),
                            ],
                            selected: {_tab},
                            onSelectionChanged: (v) {
                              setState(() => _tab = v.first);
                              _load();
                            },
                          ),
                        ),
                        if ((_tab == 0 && _posts.isEmpty) ||
                            (_tab == 1 && _replies.isEmpty))
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Center(
                                child: Text(_tab == 0 ? '暂无发帖' : '暂无回帖')),
                          ),
                        if (_tab == 0)
                          ..._posts.map((post) => PostCard(post))
                        else
                          ..._replies.map(
                            (r) => PrismCard(
                              child: PrismListTile(
                                title: Text(
                                  r['content'] ?? '',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  r['title'] ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Text(
                                  '亮了 ${r['lights'] ?? '0'}',
                                  style: const TextStyle(
                                      color: Color(0xFF868D96)),
                                ),
                                onTap: (r['tid'] ?? '').isEmpty
                                    ? null
                                    : () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => PostPage(
                                              Post(r['tid']!, r['title'] ?? ''),
                                            ),
                                          ),
                                        ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Center(
                            child: _loadingMore
                                ? const PrismProgress()
                                : Text(_next.isEmpty ? '没有更多了' : '上滑加载更多'),
                          ),
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }
}

class TeamPage extends StatefulWidget {
  final String name;
  final String logo;
  final String league;
  final String teamId;
  const TeamPage(
    this.name, {
    super.key,
    this.logo = '',
    this.league = 'nba',
    this.teamId = '',
  });
  @override
  State<TeamPage> createState() => _TeamPageState();
}

class _TeamPageState extends State<TeamPage> {
  static const _tabs = ['资讯', '赛程', '球员', '数据', '薪资', '队史'];
  int _tab = 0;
  Map<String, dynamic>? _d;
  List<Post> _fallbackPosts = [];
  List<MatchItem> _fallbackMatches = [];
  bool _loading = true;
  Object? _error;
  String _league = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var league = widget.league.toLowerCase();
      var teamId = widget.teamId;
      if (teamId.isEmpty) {
        final resolved = ExtraApi.resolveTeam(widget.name, league);
        if (resolved != null) {
          league = resolved.$1;
          teamId = resolved.$2;
        }
      }
      _league = league;
      if ((league == 'nba' || league == 'cba') && teamId.isNotEmpty) {
        final d = await ExtraApi.teamEntry(league, teamId);
        if (!mounted) return;
        setState(() {
          _d = d;
          _loading = false;
        });
        return;
      }
      // 非 NBA/CBA 球队：资讯 + 赛程兜底
      final results = await Future.wait([
        HupuApi.search(widget.name).catchError((_) => <Post>[]),
        HupuApi.schedule(league.isEmpty ? 'nba' : league)
            .catchError((_) => <(String, List<MatchItem>)>[]),
      ]);
      if (!mounted) return;
      final days = results[1] as List<(String, List<MatchItem>)>;
      setState(() {
        _fallbackPosts = results[0] as List<Post>;
        _fallbackMatches = days
            .expand((d) => d.$2)
            .where(
              (match) => match.sides.any((side) => side['name'] == widget.name),
            )
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Map<String, String> get _header =>
      m(_d?['header']).map((k, v) => MapEntry(k, s(v)));

  String get _title =>
      (_header['name'] ?? '').isEmpty ? widget.name : _header['name']!;

  Widget _headerCard() {
    final h = _header;
    final rank = h['rank'] ?? '';
    final area = (h['area'] ?? '').toUpperCase();
    final rankText = rank.isEmpty || rank == '0'
        ? ''
        : area == 'W'
            ? '西部第 $rank'
            : area == 'E'
                ? '东部第 $rank'
                : '第 $rank';
    final record =
        (h['wins'] ?? '').isEmpty ? '' : '${h['wins']}胜 ${h['losses']}负';
    final homeAway = (h['homeWins'] ?? '').isEmpty
        ? ''
        : '主场 ${h['homeWins']}-${h['homeLosses']} · 客场 ${h['awayWins']}-${h['awayLosses']}';
    return PrismCard(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            netImg(
              (h['logo'] ?? '').isEmpty ? widget.logo : h['logo']!,
              w: 64,
              h: 64,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _title,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if ((h['fullName'] ?? '').isNotEmpty &&
                      h['fullName'] != _title)
                    Text(
                      h['fullName']!,
                      style: const TextStyle(color: Color(0xFF868D96)),
                    ),
                  Text(
                    [
                      rankText,
                      record,
                      homeAway,
                    ].where((x) => x.isNotEmpty).join(' · '),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    [
                      h['arena'] ?? '',
                      if ((h['followed'] ?? '').isNotEmpty)
                        '关注 ${h['followed']}',
                    ].where((x) => x.isNotEmpty).join(' · '),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF868D96),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _newsTab() {
    final news =
        _d == null ? _fallbackPosts : (_d!['news'] as List).cast<Post>();
    if (news.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text('暂无资讯')),
        ),
      ];
    }
    return news.map((p) => PostCard(p)).toList();
  }

  List<Widget> _scheduleTab() {
    final matches = _d == null
        ? _fallbackMatches
        : (_d!['matches'] as List).cast<MatchItem>();
    if (matches.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text('暂无赛程')),
        ),
      ];
    }
    // 定位到最近一场未结束比赛附近展示全赛季
    return matches.map((match) => MatchCard(match)).toList();
  }

  List<Widget> _playersTab() {
    final players = l(_d?['players'])
        .map((e) => m(e).map((k, v) => MapEntry(k, s(v))))
        .toList()
      ..sort(
        (a, b) => (double.tryParse(b['pts'] ?? '') ?? -1).compareTo(
          double.tryParse(a['pts'] ?? '') ?? -1,
        ),
      );
    final managers = l(_d?['managers'])
        .map((e) => m(e).map((k, v) => MapEntry(k, s(v))))
        .toList();
    if (players.isEmpty && managers.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text('暂无球员数据')),
        ),
      ];
    }
    return [
      if (managers.isNotEmpty) ...[
        sectionTitle('教练组'),
        ...managers.map(
          (x) => PrismCard(
            child: PrismListTile(
              leading: PrismAvatar(
                backgroundImage: (x['photo'] ?? '').isEmpty
                    ? null
                    : NetImageProvider(x['photo']!),
              ),
              title: Text(x['name'] ?? ''),
              subtitle: Text(
                [
                  x['category'] ?? '',
                  x['engName'] ?? '',
                ].where((e) => e.isNotEmpty).join(' · '),
              ),
            ),
          ),
        ),
      ],
      sectionTitle('球员阵容'),
      dataTable(
        const [
          '球员',
          '号码',
          '位置',
          '首发',
          '时间',
          '得分',
          '篮板',
          '助攻',
          '命中率',
          '三分率',
          '罚球率',
          '抢断',
          '盖帽',
          '失误',
        ],
        [
          for (final x in players)
            [
              '${x['name']}${x['injured'] == '1' ? '（伤）' : ''}',
              x['number'] ?? '',
              x['position'] ?? '',
              x['games'] ?? '',
              x['mins'] ?? '',
              x['pts'] ?? '',
              x['reb'] ?? '',
              x['ast'] ?? '',
              x['fgp'] ?? '',
              x['tpp'] ?? '',
              x['ftp'] ?? '',
              x['stl'] ?? '',
              x['blk'] ?? '',
              x['to'] ?? '',
            ],
        ],
        firstWidth: 96,
        onRowTap: (r) {
          final x = players[r];
          if ((x['id'] ?? '').isNotEmpty) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PlayerPage(
                  x['id']!,
                  name: x['name'] ?? '',
                  league: _league.toUpperCase(),
                  logo: x['avatar'] ?? '',
                ),
              ),
            );
          }
        },
      ),
    ];
  }

  List<Widget> _statsTab() {
    List<Widget> metricsSection(String title, dynamic arr) {
      final items =
          l(arr).map((e) => m(e).map((k, v) => MapEntry(k, s(v)))).toList();
      if (items.isEmpty) return [];
      final groups = <String, List<Map<String, String>>>{};
      for (final x in items) {
        groups.putIfAbsent(x['category'] ?? '其他数据', () => []).add(x);
      }
      return [
        sectionTitle(title),
        for (final entry in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                entry.key,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Color(kRed),
                ),
              ),
            ),
          ),
          PrismCard(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final x in entry.value)
                    Container(
                      width: 104,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: .5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        children: [
                          Text(
                            x['quota'] ?? '',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            x['name'] ?? '',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF868D96),
                            ),
                          ),
                          if ((x['rank'] ?? '').isNotEmpty && x['rank'] != '0')
                            Text(
                              '联盟第${x['rank']}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(kRed),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ];
    }

    final season = s(_d?['season']);
    final widgets = <Widget>[
      if (season.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            '$season 赛季',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ...metricsSection('常规赛数据', _d?['regularStats']),
      ...metricsSection('季后赛数据', _d?['playoffStats']),
    ];
    // 历史数据矩阵
    void addHistory(String title, dynamic raw) {
      final rows = l(raw).map((r) => l(r).map(s).toList()).toList();
      if (rows.length < 2) return;
      widgets.add(sectionTitle(title));
      widgets.add(dataTable(rows.first, rows.skip(1).toList(), firstWidth: 82));
    }

    addHistory('历史场均（常规赛）', _d?['historyAvgRegular']);
    addHistory('历史场均（季后赛）', _d?['historyAvgPlayoff']);
    addHistory('历史总计（常规赛）', _d?['historySumRegular']);
    addHistory('历史总计（季后赛）', _d?['historySumPlayoff']);
    if (widgets.length <= 1) {
      return [
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text('暂无球队数据')),
        ),
      ];
    }
    return widgets;
  }

  List<Widget> _salaryTab() {
    final salary = m(_d?['salary']);
    final plates = l(salary['plates']);
    final heads = l(salary['heads']).map(s).toList();
    final items = l(salary['items']);
    if (plates.isEmpty && items.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text('暂无薪资数据')),
        ),
      ];
    }
    return [
      if (s(salary['date']).isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            '更新于 ${s(salary['date'])}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF868D96)),
          ),
        ),
      if (plates.isNotEmpty) ...[
        sectionTitle('薪资结构'),
        ...plates.map((e) {
          final plate = m(e);
          return PrismCard(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s(plate['title']),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        s(plate['value']),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Color(kRed),
                        ),
                      ),
                      if (s(plate['rank']).isNotEmpty)
                        Text(
                          '  联盟第${s(plate['rank'])}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF868D96),
                          ),
                        ),
                    ],
                  ),
                  for (final d in l(plate['details']))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          Expanded(child: Text(s(m(d)['name']))),
                          Text(s(m(d)['value'])),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
      ],
      if (items.isNotEmpty) ...[
        sectionTitle('球员薪资'),
        dataTable(
          ['球员', '年龄', ...heads],
          [
            for (final e in items)
              [
                s(m(e)['name']),
                s(m(e)['age']),
                for (final c in l(m(e)['cells']))
                  [
                    s(m(c)['salary']),
                    if (s(m(c)['option']).isNotEmpty) s(m(c)['option']),
                    if (s(m(c)['restricted']).isNotEmpty) s(m(c)['restricted']),
                  ].join(' '),
              ],
          ],
          firstWidth: 96,
          onRowTap: (r) {
            final item = m(items[r]);
            if (s(item['id']).isNotEmpty) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PlayerPage(
                    s(item['id']),
                    name: s(item['name']),
                    league: _league.toUpperCase(),
                    logo: s(item['avatar']),
                  ),
                ),
              );
            }
          },
        ),
      ],
    ];
  }

  List<Widget> _historyTab() {
    final honors = l(_d?['honors'])
        .map((e) => m(e).map((k, v) => MapEntry(k, s(v))))
        .toList();
    final retired = l(_d?['retired'])
        .map((e) => m(e).map((k, v) => MapEntry(k, s(v))))
        .toList();
    List<Widget> records(String title, dynamic arr) {
      final items =
          l(arr).map((e) => m(e).map((k, v) => MapEntry(k, s(v)))).toList();
      if (items.isEmpty) return [];
      return [
        sectionTitle(title),
        ...items.map(
          (x) => PrismCard(
            child: PrismListTile(
              leading: PrismAvatar(
                backgroundImage: (x['photo'] ?? '').isEmpty
                    ? null
                    : NetImageProvider(x['photo']!),
              ),
              title: Text(x['name'] ?? ''),
              subtitle: Text(x['player'] ?? ''),
              trailing: Text(
                x['value'] ?? '',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Color(kRed),
                ),
              ),
            ),
          ),
        ),
      ];
    }

    final widgets = <Widget>[
      if (honors.isNotEmpty) ...[
        sectionTitle('球队荣誉'),
        ...honors.map(
          (x) => PrismCard(
            child: PrismListTile(
              leading: const Icon(Icons.emoji_events, color: Color(kRed)),
              title: Text(x['title'] ?? ''),
              subtitle: Text(x['seasons'] ?? ''),
            ),
          ),
        ),
      ],
      ...records('队史纪录（常规赛）', _d?['recordsRegular']),
      ...records('队史纪录（季后赛）', _d?['recordsPlayoff']),
      if (retired.isNotEmpty) ...[
        sectionTitle('退役球衣'),
        dataTable(
          const ['号码', '球员', '位置', '生涯', '退役'],
          [
            for (final x in retired)
              [
                x['number'] ?? '',
                x['name'] ?? '',
                x['position'] ?? '',
                x['career'] ?? '',
                x['retired'] ?? '',
              ],
          ],
          firstWidth: 64,
        ),
      ],
    ];
    if (widgets.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text('暂无队史数据')),
        ),
      ];
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final hasEntry = _d != null;
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(
          context,
          _title,
          actions: [
            PrismIconButton(icon: const Icon(Icons.refresh), onPressed: _load),
          ],
        ),
        body: _loading
            ? skeletonList()
            : _error != null
                ? errorRetry(_error!, _load)
                : Column(
                    children: [
                      _headerCard(),
                      if (hasEntry)
                        officialTabs(
                          labels: _tabs,
                          selected: _tab,
                          expand: true,
                          onTap: (n) => setState(() => _tab = n),
                        ),
                      Expanded(
                        child: TabSwipe(
                          onPrev: () {
                            if (_tab > 0) setState(() => _tab--);
                          },
                          onNext: () {
                            if (_tab < _tabs.length - 1) {
                              setState(() => _tab++);
                            }
                          },
                          child: PrismRefresh(
                            onRefresh: _load,
                            color: const Color(kRed),
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.only(bottom: 112),
                              children: !hasEntry
                                  ? [
                                      sectionTitle('赛程'),
                                      ..._scheduleTab(),
                                      sectionTitle('球队资讯'),
                                      ..._newsTab(),
                                    ]
                                  : switch (_tab) {
                                      0 => _newsTab(),
                                      1 => _scheduleTab(),
                                      2 => _playersTab(),
                                      3 => _statsTab(),
                                      4 => _salaryTab(),
                                      _ => _historyTab(),
                                    },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

class ImagePage extends StatelessWidget {
  final String url;
  const ImagePage(this.url, {super.key});
  @override
  Widget build(BuildContext context) {
    return SwipeBack(
      child: PrismScaffold(
        backgroundColor: Colors.black,
        appBar: PrismAppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('图片'),
          actions: [
            PrismIconButton(
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: url));
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('图片链接已复制')));
                }
              },
            ),
          ],
        ),
        body: Center(
          child: InteractiveViewer(
            minScale: 0.5,
            maxScale: 5,
            child: Image(image: NetImageProvider(url), fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}

// ---------- 搜索 ----------

/// 专题内容页（置顶专题条 type=SUBJECT）：官方专题无公开详情接口
/// （实测 news/v2 下 subject/topic/detail 等均无此资源），故原生专题页：
/// 头图+标题+时间+评论/点亮，下方专题相关资讯（同频道资讯流剔除
/// 官方专题页（v1.0.84 按官方逻辑重做）：头图+专题徽标+标题+时间+
/// 评论/点亮数，下方 groups 分组（组标题=比赛比分）专题内资讯列表，
/// 条目带来源（组标题）/时间/评论数，帖子条进帖子、MATCH 条进比赛页。
/// 数据走官方 subjectNews 接口，不拼同频道流、不跳搜索。
class SubjectPage extends StatefulWidget {
  final Post post;
  const SubjectPage(this.post, {super.key});
  @override
  State<SubjectPage> createState() => _SubjectPageState();
}

class _SubjectPageState extends State<SubjectPage> {
  Map<String, dynamic> _d = {};
  bool _loading = true;
  Object? _error;
  String get _newsId {
    final parts = widget.post.tid.split(':');
    return parts.length > 1 ? parts[1] : '';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await HupuApi.subjectNews(_newsId);
      if (mounted) {
        setState(() {
          _d = d;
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

  Post _itemPost(Map<String, dynamic> o, String groupTitle) {
    final link = s(o['link']);
    var tid = s(o['tid']);
    if (tid.isEmpty) {
      tid = RegExp(r'(?:bbs/topic/|bbs/)(\d{5,})').firstMatch(link)?.group(1) ??
          '';
    }
    if (tid.isEmpty && s(o['linkType']).toUpperCase() == 'MATCH') {
      final mid =
          RegExp(r'matchId=(\d+)').firstMatch(link)?.group(1) ?? '';
      if (mid.isNotEmpty) tid = 'match:$mid:$groupTitle';
    }
    return Post(
      tid,
      s(o['title']).trim(),
      img: normUrl(s(o['img'])),
      author: groupTitle,
      replies: i(o['replies']),
      lights: i(o['lights']),
      recommend: i(o['lights']),
      time: s(o['publishTime']).length > 16
          ? s(o['publishTime']).substring(0, 16)
          : s(o['publishTime']),
    );
  }

  void _openMatch(Post p) {
    // tid=match:<matchId>:<组标题 如 凯尔特人134-120骑士>
    final rest = p.tid.substring(6);
    final sep = rest.indexOf(':');
    final mid = sep > 0 ? rest.substring(0, sep) : rest;
    final group = sep > 0 ? rest.substring(sep + 1) : '';
    final mm =
        RegExp(r'^(.+?)(\d+)-(\d+)(.+)$').firstMatch(group.trim());
    final sides = mm == null
        ? <Map<String, String>>[]
        : [
            {'name': mm.group(1)!, 'logo': '', 'score': mm.group(2)!},
            {'name': mm.group(4)!, 'logo': '', 'score': mm.group(3)!},
          ];
    Navigator.push(
      context,
      pushRoute(MatchPage(MatchItem(
        mid,
        '已结束',
        'NBA常规赛',
        p.time,
        sides,
        '',
        '',
        '',
        '',
        businessType: 'basketball',
        subBusinessType: 'basketball',
      ))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final title = s(_d['title']).isEmpty ? post.title : s(_d['title']);
    final img = normUrl(s(_d['img'])).isEmpty ? post.img : normUrl(s(_d['img']));
    final replies = _d.isEmpty ? post.replies : i(_d['replies']);
    final lights = _d.isEmpty ? post.lights : i(_d['lights']);
    final groups = l(_d['groups']);
    return PrismScaffold(
      appBar: PrismAppBar(title: const Text('专题')),
      body: PrismRefresh(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (img.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: netImg(img, w: 720, h: 405),
                ),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                officialBadge(
                    s(_d['signboard']).isEmpty ? '专题' : s(_d['signboard'])),
                if (i(_d['newsCount']) > 0) ...[
                  const SizedBox(width: 8),
                  Text(
                    '共 ${i(_d['newsCount'])} 条资讯',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF868D96)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                fontSize: 21,
                height: 1.4,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              [
                if (post.time.isNotEmpty) post.time,
                '评论 $replies',
                '点亮 $lights',
              ].join('  ·  '),
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF868D96)),
            ),
            const SizedBox(height: 20),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: PrismProgress()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Column(
                  children: [
                    Text('专题加载失败：${friendlyError(_error!)}'),
                    const SizedBox(height: 12),
                    PrismFilledButton(onPressed: _load, child: const Text('重试')),
                  ],
                ),
              )
            else if (groups.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: Text('专题暂无资讯，下拉刷新试试')),
              )
            else
              for (final g in groups) ...[
                if (s(m(g)['title']).isNotEmpty) ...[
                  Text(
                    s(m(g)['title']),
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                ],
                for (final e in l(m(g)['news']))
                  Builder(builder: (context) {
                    final p = _itemPost(m(e), s(m(g)['title']));
                    if (p.tid.isEmpty || p.title.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    if (p.tid.startsWith('match:')) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: PrismCard(
                          child: PrismInkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _openMatch(p),
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 13, 16, 12),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        officialBadge('比赛评分'),
                                        const SizedBox(height: 6),
                                        Text(
                                          p.title,
                                          style: const TextStyle(
                                              fontSize: 16.5, height: 1.38),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          [p.author, p.time]
                                              .where((x) => x.isNotEmpty)
                                              .join('  ·  '),
                                          style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF868D96)),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right,
                                      color: Color(0xFF8A9099)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: PostCard(p),
                    );
                  }),
                const SizedBox(height: 14),
              ],
          ],
        ),
      ),
    );
  }
}

class SearchPage extends StatefulWidget {
  final String initialQuery;
  const SearchPage({super.key, this.initialQuery = ''});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<Post> _results = [];
  List<String> _hot = [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _page = 1;
  String _last = '';
  bool _searched = false;
  Object? _error;
  @override
  void initState() {
    super.initState();
    HupuApi.hotSearches().then((h) {
      if (mounted) setState(() => _hot = h);
    }).catchError((_) {});
    if (widget.initialQuery.isNotEmpty) {
      _ctrl.text = widget.initialQuery;
      _search(widget.initialQuery);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    // 搜索防抖 400ms
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(q));
  }

  Future<void> _search(String q) async {
    q = q.trim();
    if (q.isEmpty || q == _last) return;
    _last = q;
    setState(() {
      _loading = true;
      _searched = true;
      _error = null;
    });
    final history = List<String>.from(Store.data['searchHistory'] ?? []);
    history.remove(q);
    history.insert(0, q);
    Store.data['searchHistory'] = history.take(20).toList();
    Store.save();
    try {
      final r = await HupuApi.search(q);
      if (mounted) {
        setState(() {
          _results = r;
          _page = 1;
          _hasMore = r.length >= 6;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e;
          _results = [];
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _last.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final r = await HupuApi.search(_last, page: _page + 1);
      if (!mounted) return;
      final seen = _results.map((e) => e.tid).toSet();
      setState(() {
        _results = [..._results, ...r.where((e) => seen.add(e.tid))];
        _page++;
        _hasMore = r.length >= 6;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = List<String>.from(Store.data['searchHistory'] ?? []);
    return PopScope(
      // 搜索出结果后按返回：先回搜索首页（历史/热门），再按才回上一界面
      canPop: !_searched,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _ctrl.clear();
        _debounce?.cancel();
        setState(() {
          _results = [];
          _last = '';
          _searched = false;
          _error = null;
        });
      },
      child: PrismScaffold(
        appBar: topBar(context, '搜索'),
        body: Column(
          children: [
            Container(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF050505)
                  : Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: '搜索帖子、专区、球队',
                        hintStyle: const TextStyle(
                          fontSize: 14,
                          color: Color(0xFF9AA0A8),
                        ),
                        prefixIcon: const Icon(
                          Icons.search,
                          size: 20,
                          color: Color(0xFF9AA0A8),
                        ),
                        suffixIcon: _ctrl.text.isEmpty
                            ? null
                            : PrismIconButton(
                                icon: const Icon(
                                  Icons.cancel,
                                  size: 18,
                                  color: Color(0xFFC3C7CE),
                                ),
                                onPressed: () {
                                  _ctrl.clear();
                                  _debounce?.cancel();
                                  setState(() {
                                    _results = [];
                                    _last = '';
                                    _searched = false;
                                    _error = null;
                                  });
                                },
                              ),
                        filled: true,
                        fillColor:
                            Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF1E1E22)
                                : const Color(0xFFF4F5F7),
                        isDense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (q) {
                        setState(() {});
                        _onChanged(q);
                      },
                      onSubmitted: _search,
                    ),
                  ),
                  PrismTextButton(
                    style: PrismTextButton.styleFrom(
                      foregroundColor: const Color(kRed),
                      textStyle: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () {
                      _last = '';
                      _search(_ctrl.text);
                    },
                    child: const Text('搜索'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? skeletonList()
                  : _error != null
                      ? errorRetry(_error!, () {
                          _last = '';
                          _search(_ctrl.text);
                        })
                      : _searched && _results.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.search_off_outlined,
                                      size: 42, color: Color(0xFFB8BCC4)),
                                  const SizedBox(height: 10),
                                  Text('没有找到「$_last」相关帖子',
                                      style: const TextStyle(
                                          color: Color(0xFF8A8F98))),
                                ],
                              ),
                            )
                          : _results.isNotEmpty
                              ? NotificationListener<ScrollNotification>(
                                  onNotification: (n) {
                                    if (n.metrics.pixels >
                                        n.metrics.maxScrollExtent - 600) {
                                      _loadMore();
                                    }
                                    return false;
                                  },
                                  child: postFeed(
                                    _results,
                                    footer: Padding(
                                      padding: const EdgeInsets.all(20),
                                      child: Center(
                                        child: _loadingMore
                                            ? const PrismProgress()
                                            : Text(
                                                _hasMore ? '上滑加载更多' : '没有更多了'),
                                      ),
                                    ),
                                  ),
                                )
                              : ListView(
                                  padding: const EdgeInsets.all(16),
                                  children: [
                                    if (history.isNotEmpty) ...[
                                      Row(
                                        children: [
                                          const Expanded(
                                            child: Text(
                                              '搜索历史',
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          PrismIconButton(
                                            icon: const Icon(
                                              Icons.delete_outline,
                                              size: 19,
                                              color: Color(0xFF9AA0A8),
                                            ),
                                            tooltip: '清空历史',
                                            onPressed: () {
                                              Store.data['searchHistory'] = [];
                                              Store.save();
                                              setState(() {});
                                            },
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          for (final h in history)
                                            ActionChip(
                                              label: Text(h),
                                              onPressed: () {
                                                _ctrl.text = h;
                                                _last = '';
                                                _search(h);
                                              },
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 20),
                                    ],
                                    Row(
                                      children: [
                                        Container(
                                          width: 3.5,
                                          height: 16,
                                          decoration: BoxDecoration(
                                            color: const Color(kRed),
                                            borderRadius:
                                                BorderRadius.circular(2),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const Text(
                                          '热门搜索',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    PrismCard(
                                      margin: EdgeInsets.zero,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 6),
                                        child: Column(
                                          children: [
                                            for (var r = 0;
                                                r * 2 < _hot.length;
                                                r++)
                                              Row(
                                                children: [
                                                  for (var c = 0; c < 2; c++)
                                                    Expanded(
                                                      child:
                                                          r * 2 + c <
                                                                  _hot.length
                                                              ? PrismInkWell(
                                                                  onTap: () {
                                                                    final q = _hot[
                                                                        r * 2 +
                                                                            c];
                                                                    _ctrl.text =
                                                                        q;
                                                                    _last = '';
                                                                    _search(q);
                                                                  },
                                                                  child:
                                                                      Padding(
                                                                    padding: const EdgeInsets
                                                                        .symmetric(
                                                                        vertical:
                                                                            11),
                                                                    child: Row(
                                                                      children: [
                                                                        SizedBox(
                                                                          width:
                                                                              20,
                                                                          child:
                                                                              Text(
                                                                            '${r * 2 + c + 1}',
                                                                            style:
                                                                                TextStyle(
                                                                              fontSize: 14,
                                                                              fontWeight: FontWeight.w800,
                                                                              color: r * 2 + c < 3 ? const Color(kRed) : const Color(0xFF8A9099),
                                                                            ),
                                                                          ),
                                                                        ),
                                                                        Expanded(
                                                                          child:
                                                                              Text(
                                                                            _hot[r * 2 +
                                                                                c],
                                                                            maxLines:
                                                                                1,
                                                                            overflow:
                                                                                TextOverflow.ellipsis,
                                                                            style:
                                                                                const TextStyle(fontSize: 14.5),
                                                                          ),
                                                                        ),
                                                                        if (r * 2 +
                                                                                c <
                                                                            3)
                                                                          officialBadge(
                                                                              '热'),
                                                                        const SizedBox(
                                                                            width:
                                                                                8),
                                                                      ],
                                                                    ),
                                                                  ),
                                                                )
                                                              : const SizedBox
                                                                  .shrink(),
                                                    ),
                                                ],
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- 帖子详情 ----------
