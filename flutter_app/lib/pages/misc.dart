part of '../main.dart';

class MessagesPage extends StatefulWidget {
  const MessagesPage({super.key});
  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  static const _tabs = [(2, '回复'), (1, '@我'), (3, '点亮')];
  int _tab = 0;
  List<Map<String, String>> _items = [];
  String _next = '';
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final gen = ++_gen;
    setState(() {
      _loading = true;
      _error = null;
      _next = '';
    });
    try {
      final (items, next) = await ExtraApi.messages(_tabs[_tab].$1);
      if (!mounted || gen != _gen) return;
      setState(() {
        _items = items;
        _next = next;
        _loading = false;
      });
      unread.value = await ExtraApi.unreadCount();
    } catch (e) {
      if (mounted && gen == _gen) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _next.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final (items, next) = await ExtraApi.messages(
        _tabs[_tab].$1,
        pageStr: _next,
      );
      if (!mounted) return;
      final seen = _items
          .map((x) => '${x['type']}/${x['tid']}/${x['pid']}/${x['time']}')
          .toSet();
      setState(() {
        _items = [
          ..._items,
          ...items.where(
            (x) =>
                seen.add('${x['type']}/${x['tid']}/${x['pid']}/${x['time']}'),
          ),
        ];
        _next = next;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(
          context,
          '消息中心',
          actions: [
            PrismIconButton(icon: const Icon(Icons.refresh), onPressed: _load),
          ],
        ),
        body: Column(
          children: [
            officialTabs(
              labels: _tabs.map((e) => e.$2).toList(),
              selected: _tab,
              expand: true,
              onTap: (n) {
                if (n != _tab) {
                  setState(() => _tab = n);
                  _load();
                }
              },
            ),
            Expanded(
              child: TabSwipe(
                onPrev: () {
                  if (_tab > 0) {
                    setState(() => _tab--);
                    _load();
                  }
                },
                onNext: () {
                  if (_tab < _tabs.length - 1) {
                    setState(() => _tab++);
                    _load();
                  }
                },
                child: !ExtraApi.loggedIn
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('请先登录后查看消息'),
                            const SizedBox(height: 12),
                            PrismFilledButton(
                              onPressed: () async {
                                if (await doWebLogin(context) && mounted) {
                                  _load();
                                }
                              },
                              child: const Text('网页登录'),
                            ),
                          ],
                        ),
                      )
                    : _loading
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
                                  child: ListView.builder(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(
                                      parent: BouncingScrollPhysics(),
                                    ),
                                    padding: const EdgeInsets.only(bottom: 112),
                                    itemCount: _items.length + 1,
                                    itemBuilder: (_, n) {
                                      if (n == _items.length) {
                                        return Padding(
                                          padding: const EdgeInsets.all(20),
                                          child: Center(
                                            child: _loadingMore
                                                ? const PrismProgress()
                                                : Text(
                                                    _next.isEmpty
                                                        ? (_items.isEmpty
                                                            ? '暂无消息'
                                                            : '没有更多了')
                                                        : '上滑加载更多',
                                                  ),
                                          ),
                                        );
                                      }
                                      final item = _items[n];
                                      final tid = item['tid'] ?? '';
                                      return PrismCard(
                                        child: PrismInkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: tid.isEmpty || tid == '0'
                                              ? null
                                              : () => Navigator.push(
                                                    context,
                                                    MaterialPageRoute(
                                                      builder: (_) => PostPage(
                                                        Post(
                                                            tid,
                                                            item['title'] ??
                                                                ''),
                                                      ),
                                                    ),
                                                  ),
                                          child: Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    PrismAvatar(
                                                      radius: 16,
                                                      backgroundImage:
                                                          (item['avatar'] ?? '')
                                                                  .isEmpty
                                                              ? null
                                                              : NetImageProvider(
                                                                  item[
                                                                      'avatar']!,
                                                                ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Text(
                                                        item['user'] ?? '',
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ),
                                                    Text(
                                                      item['time'] ?? '',
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        color:
                                                            Color(0xFF868D96),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  item['content'] ?? '',
                                                  style: const TextStyle(
                                                    fontSize: 14.5,
                                                    height: 1.5,
                                                  ),
                                                ),
                                                if ((item['quote'] ?? '')
                                                    .isNotEmpty) ...[
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    '引用：${item['quote']}',
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color: Color(0xFF868D96),
                                                    ),
                                                  ),
                                                ],
                                                if ((item['title'] ?? '')
                                                    .isNotEmpty) ...[
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    '原帖：${item['title']}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color: Color(kRed),
                                                    ),
                                                  ),
                                                ],
                                                if ((item['lights'] ?? '')
                                                    .isNotEmpty)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                      top: 6,
                                                    ),
                                                    child: Text(
                                                      '亮了 ${item['lights']}',
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        color: Color(0xFF868D96),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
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

// ---------- 浏览历史 ----------
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  @override
  Widget build(BuildContext context) {
    final entries =
        (Store.data[historyKey()] as List? ?? []).map((e) => m(e)).toList();
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(
          context,
          '浏览历史',
          actions: [
            if (entries.isNotEmpty)
              PrismIconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: '清空',
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (_) => PrismAlertDialog(
                      title: const Text('清空全部浏览历史？'),
                      actions: [
                        PrismTextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('取消'),
                        ),
                        PrismFilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('清空'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    Store.data[historyKey()] = [];
                    Store.save();
                    setState(() {});
                  }
                },
              ),
          ],
        ),
        body: entries.isEmpty
            ? const Center(child: Text('暂无浏览历史'))
            : ListView.builder(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 112),
                itemCount: entries.length,
                itemBuilder: (_, n) {
                  final e = entries[n];
                  return Dismissible(
                    key: ValueKey(s(e['tid'])),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: const Color(kRed),
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      child: const Icon(Icons.delete, color: Colors.white),
                    ),
                    onDismissed: (_) {
                      final list = List.of(
                        Store.data[historyKey()] as List? ?? [],
                      );
                      list.removeWhere((x) => s(m(x)['tid']) == s(e['tid']));
                      Store.data[historyKey()] = list;
                      Store.save();
                      setState(() {});
                    },
                    child: PostCard(
                      Post(
                        s(e['tid']),
                        s(e['title']),
                        img: s(e['img']),
                        author: s(e['author']),
                        label: s(e['label']),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

// ---------- 频道管理 ----------
class ChannelManagePage extends StatefulWidget {
  const ChannelManagePage({super.key});
  @override
  State<ChannelManagePage> createState() => _ChannelManagePageState();
}

class _ChannelManagePageState extends State<ChannelManagePage> {
  late List<String> _order;
  late Set<String> _hidden;
  late String _defaultId;

  @override
  void initState() {
    super.initState();
    _order = List<String>.from(Store.data['channelOrder'] ?? []);
    _hidden = List<String>.from(Store.data['channelHidden'] ?? []).toSet();
    _defaultId = Store.data['defaultChannel'] as String? ?? 'nba';
    for (final id in _defaultChannelIds) {
      if (!_order.contains(id)) _order.add(id);
    }
    for (final c in _channels) {
      if (!_order.contains(c.$1)) {
        _order.add(c.$1);
        if (!_defaultChannelIds.contains(c.$1)) _hidden.add(c.$1);
      }
    }
  }

  void _save() {
    Store.data['channelOrder'] = _order;
    Store.data['channelHidden'] = _hidden.toList();
    Store.data['defaultChannel'] = _defaultId;
    Store.save();
  }

  @override
  Widget build(BuildContext context) {
    final byId = {for (final c in _channels) c.$1: c};
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(
          context,
          '频道管理',
          actions: [
            PrismTextButton(
              onPressed: () {
                setState(() {
                  _order = [
                    ..._defaultChannelIds,
                    ..._channels
                        .map((c) => c.$1)
                        .where((id) => !_defaultChannelIds.contains(id)),
                  ];
                  _hidden = _channels
                      .map((c) => c.$1)
                      .where((id) => !_defaultChannelIds.contains(id))
                      .toSet();
                  _defaultId = 'nba';
                });
                _save();
              },
              child: const Text('恢复默认'),
            ),
          ],
        ),
        body: ReorderableListView.builder(
          padding: const EdgeInsets.only(bottom: 112),
          itemCount: _order.length,
          onReorder: (oldIndex, newIndex) {
            setState(() {
              if (newIndex > oldIndex) newIndex--;
              final id = _order.removeAt(oldIndex);
              _order.insert(newIndex, id);
            });
            _save();
          },
          itemBuilder: (_, n) {
            final id = _order[n];
            final channel = byId[id]!;
            final core = _coreChannelIds.contains(id);
            return PrismCard(
              key: ValueKey(id),
              child: PrismListTile(
                leading: const Icon(
                  Icons.drag_handle,
                  color: Color(0xFFB8BCC4),
                ),
                title: Text(channel.$2),
                subtitle: core ? const Text('核心频道') : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PrismTextButton(
                      onPressed: _hidden.contains(id)
                          ? null
                          : () {
                              setState(() => _defaultId = id);
                              _save();
                            },
                      child: Text(
                        _defaultId == id ? '默认首页' : '设为默认',
                        style: TextStyle(
                          color: _defaultId == id
                              ? const Color(0xFFEA0E20)
                              : null,
                          fontWeight: _defaultId == id
                              ? FontWeight.bold
                              : null,
                        ),
                      ),
                    ),
                    PrismSwitch(
                      value: !_hidden.contains(id),
                      onChanged: core
                          ? null
                          : (v) {
                              var fellBack = false;
                              setState(() {
                                if (v) {
                                  _hidden.remove(id);
                                } else {
                                  _hidden.add(id);
                                  if (_defaultId == id) {
                                    _defaultId = 'nba';
                                    fellBack = true;
                                  }
                                }
                              });
                              _save();
                              if (fellBack && mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('默认首页已隐藏，已回退为 NBA'),
                                  ),
                                );
                              }
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ---------- 联赛榜单 ----------
class StandingsPage extends StatefulWidget {
  final String initialLeague;
  const StandingsPage({super.key, this.initialLeague = 'nba'});
  @override
  State<StandingsPage> createState() => _StandingsPageState();
}

class _StandingsPageState extends State<StandingsPage> {
  int _league = 0;
  int _tab = 0; // 0 榜单 1 球员榜
  int _group = 0;
  Map<String, dynamic>? _standings;
  List<Map<String, dynamic>> _leaders = [];
  bool _loading = true;
  Object? _error;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    final idx = ExtraApi.leagues.indexWhere(
      (l) => l.$1 == widget.initialLeague,
    );
    if (idx >= 0) _league = idx;
    _load();
  }

  Future<void> _load() async {
    final gen = ++_gen;
    final (id, label, dataId, _) = ExtraApi.leagues[_league];
    setState(() {
      _loading = true;
      _error = null;
      _group = 0;
    });
    try {
      final standings = await ExtraApi.standings(id, label, dataId);
      if (!mounted || gen != _gen) return;
      setState(() {
        _standings = standings;
        _loading = false;
      });
    } catch (e) {
      if (mounted && gen == _gen) {
        setState(() {
          _standings = null;
          _error = e;
          _loading = false;
        });
      }
    }
    try {
      final leaders = await ExtraApi.playerLeaders(id, dataId);
      if (mounted && gen == _gen) setState(() => _leaders = leaders);
    } catch (_) {
      if (mounted && gen == _gen) setState(() => _leaders = []);
    }
  }

  void _switchLeague(int n) {
    if (n < 0 || n >= ExtraApi.leagues.length || n == _league) return;
    setState(() => _league = n);
    _load();
  }

  Widget _tableTab() {
    if (_loading && _standings == null) return skeletonList();
    if (_error != null && _standings == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$_error'.replaceFirst('Exception: ', '')),
            const SizedBox(height: 10),
            PrismFilledButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final groups = l(_standings?['groups']);
    if (groups.isEmpty) return const Center(child: Text('暂无榜单数据'));
    final group = m(groups[_group.clamp(0, groups.length - 1)]);
    final columns = l(group['columns']).map(s).toList();
    final rows = l(group['rows']);
    return Column(
      children: [
        if (groups.length > 1)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                for (var n = 0; n < groups.length; n++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(s(m(groups[n])['title'])),
                      selected: _group == n,
                      onSelected: (_) => setState(() => _group = n),
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  s(group['title']),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                s(_standings?['source']),
                style: const TextStyle(fontSize: 11, color: Color(0xFF868D96)),
              ),
            ],
          ),
        ),
        Expanded(
          child: PrismRefresh(
            onRefresh: _load,
            color: const Color(kRed),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.only(bottom: 112),
              itemCount: rows.length + 1,
              itemBuilder: (_, n) {
                if (n == 0) {
                  return PrismCard(
                    color:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 34,
                            child: Text(
                              '#',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const Expanded(
                            child: Text(
                              '球队/球员',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          for (final c in columns)
                            SizedBox(
                              width: 62,
                              child: Text(
                                c,
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }
                final row = m(rows[n - 1]);
                final values = l(row['values']).map(s).toList();
                final rank = int.tryParse(s(row['rank'])) ?? 99;
                final leagueId = ExtraApi.leagues[_league].$1;
                return PrismCard(
                  child: PrismInkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TeamPage(
                          s(row['name']),
                          logo: s(row['logo']),
                          league: leagueId,
                          teamId: s(row['teamId']),
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 34,
                            child: Text(
                              s(row['rank']),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: rank <= 3
                                    ? const Color(kRed)
                                    : const Color(0xFF868D96),
                              ),
                            ),
                          ),
                          if (s(row['logo']).isNotEmpty) ...[
                            netImg(
                              s(row['logo']),
                              w: 24,
                              h: 24,
                              fit: BoxFit.contain,
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              s(row['name']),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          for (var c = 0; c < columns.length; c++)
                            SizedBox(
                              width: 62,
                              child: Text(
                                c < values.length ? values[c] : '–',
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: [
                                    '积分',
                                    '总分',
                                    '战力分',
                                    '胜率',
                                  ].contains(columns[c])
                                      ? FontWeight.w800
                                      : FontWeight.normal,
                                  color: [
                                    '积分',
                                    '总分',
                                    '战力分',
                                    '胜率',
                                  ].contains(columns[c])
                                      ? const Color(kRed)
                                      : null,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _playersTab() {
    if (_leaders.isEmpty) {
      return const Center(child: Text('该赛事暂无球员单项榜'));
    }
    return PrismRefresh(
      onRefresh: _load,
      color: const Color(kRed),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.only(bottom: 112),
        itemCount: _leaders.length,
        itemBuilder: (_, n) =>
            _LeaderCard(_leaders[n], league: ExtraApi.leagues[_league].$1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(
          context,
          '联赛榜单',
          actions: [
            PrismIconButton(icon: const Icon(Icons.refresh), onPressed: _load),
          ],
        ),
        body: Column(
          children: [
            officialTabs(
              labels: ExtraApi.leagues.map((l) => l.$2).toList(),
              selected: _league,
              onDoubleTapSelected: _load,
              onTap: _switchLeague,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Row(
                children: [
                  Text(
                    '${ExtraApi.leagues[_league].$2} · ${ExtraApi.leagues[_league].$4}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('榜单')),
                      ButtonSegment(value: 1, label: Text('球员榜')),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (v) => setState(() => _tab = v.first),
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabSwipe(
                onPrev: () => _switchLeague(_league - 1),
                onNext: () => _switchLeague(_league + 1),
                child: _tab == 0 ? _tableTab() : _playersTab(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LeaderCard extends StatefulWidget {
  final Map<String, dynamic> category;
  final String league;
  const _LeaderCard(this.category, {required this.league});
  @override
  State<_LeaderCard> createState() => _LeaderCardState();
}

class _LeaderCardState extends State<_LeaderCard> {
  List<Map<String, dynamic>> _full = [];
  bool _loadingFull = false;

  @override
  Widget build(BuildContext context) {
    final players = _full.isNotEmpty
        ? _full
        : l(widget.category['players']).map((e) => m(e)).toList();
    final query = s(widget.category['query']);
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
                    s(widget.category['name']),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (query.isNotEmpty && _full.isEmpty)
                  PrismTextButton(
                    onPressed: _loadingFull
                        ? null
                        : () async {
                            setState(() => _loadingFull = true);
                            try {
                              final full = await ExtraApi.leaderTop10(query);
                              if (mounted) {
                                setState(() {
                                  _full = full;
                                  _loadingFull = false;
                                });
                              }
                            } catch (_) {
                              if (mounted) setState(() => _loadingFull = false);
                            }
                          },
                    child: Text(_loadingFull ? '加载中…' : '前 10'),
                  ),
              ],
            ),
            if (players.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '点「前 10」加载',
                  style: TextStyle(color: Color(0xFF868D96)),
                ),
              ),
            for (final player in players)
              PrismInkWell(
                onTap: s(player['playerId']).isEmpty
                    ? null
                    : () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PlayerPage(
                              s(player['playerId']),
                              name: s(player['name']),
                              league: widget.league.toUpperCase(),
                              logo: s(player['photo']),
                            ),
                          ),
                        ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 30,
                        child: Text(
                          '${player['rank']}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: i(player['rank']) <= 3
                                ? const Color(kRed)
                                : const Color(0xFF868D96),
                          ),
                        ),
                      ),
                      PrismAvatar(
                        radius: 15,
                        backgroundImage: s(player['photo']).isEmpty
                            ? null
                            : NetImageProvider(s(player['photo'])),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s(player['name']),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              [
                                s(player['team']),
                                s(player['detail']),
                              ].where((x) => x.isNotEmpty).join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF868D96),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        s(player['value']),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Color(kRed),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------- 发帖（文字/图片上传） ----------
class NewPostPage extends StatefulWidget {
  final int topicId;
  final String zoneName;
  const NewPostPage({super.key, this.topicId = 0, this.zoneName = ''});
  @override
  State<NewPostPage> createState() => _NewPostPageState();
}

class _NewPostPageState extends State<NewPostPage> {
  final _titleCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  final _pathCtrl = TextEditingController();
  Zone? _zone;
  List<Zone> _zones = [];
  final List<List<int>> _images = [];
  bool _publishing = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    if (widget.topicId > 0) {
      _zone = Zone(widget.topicId, widget.zoneName, '', '');
    }
    _loadZones();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    _pathCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadZones() async {
    try {
      final cats = await HupuApi.zones();
      if (!mounted) return;
      setState(() {
        _zones = cats.expand((c) => c.$2).toList();
        // 我的关注优先
        final followed = (Store.data['followedZones'] as List? ?? [])
            .map(
              (e) => Zone(
                i(m(e)['id']),
                s(m(e)['name']),
                s(m(e)['logo']),
                s(m(e)['count']),
              ),
            )
            .toList();
        final seen = followed.map((z) => z.topicId).toSet();
        _zones = [...followed, ..._zones.where((z) => seen.add(z.topicId))];
      });
    } catch (_) {}
  }

  Future<void> _pickImages() async {
    final picked = await pickImagesNative();
    if (picked.isNotEmpty) {
      setState(() => _images.addAll(picked.take(9 - _images.length)));
      return;
    }
    if (!mounted) return;
    // 非安卓兜底：输入本地图片路径
    final path = await showDialog<String>(
      context: context,
      builder: (_) => PrismAlertDialog(
        title: const Text('添加图片'),
        content: TextField(
          controller: _pathCtrl,
          decoration: const InputDecoration(
            hintText: '本地图片路径',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          PrismTextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          PrismFilledButton(
            onPressed: () => Navigator.pop(context, _pathCtrl.text.trim()),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (path != null && path.isNotEmpty) {
      try {
        final bytes = await File(path).readAsBytes();
        if (mounted) setState(() => _images.add(bytes));
      } catch (_) {
        if (mounted) snack(context, '读取图片失败');
      }
    }
  }

  Future<void> _publish() async {
    if (_publishing) return;
    if (!guardWebWriteUi(context)) return;
    if (!ExtraApi.loggedIn) {
      final ok = await doWebLogin(context);
      if (!ok) return;
    }
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      snack(context, '请填写标题');
      return;
    }
    if (_zone == null) {
      snack(context, '请选择专区');
      return;
    }
    setState(() {
      _publishing = true;
      _status = _images.isEmpty ? '发布中…' : '上传图片中…';
    });
    try {
      final urls = <String>[];
      for (var n = 0; n < _images.length; n++) {
        if (mounted) {
          setState(() => _status = '上传图片 ${n + 1}/${_images.length}…');
        }
        urls.add(await ExtraApi.uploadImage(_images[n]));
      }
      if (mounted) setState(() => _status = '发布中…');
      final signature = s(Store.data['signature']);
      final content = _contentCtrl.text.trim();
      final full = signature.isEmpty
          ? content
          : (content.isEmpty ? signature : '$content\n$signature');
      final tid = await ExtraApi.createThread(
        _zone!.topicId,
        title,
        full,
        urls,
      );
      if (!mounted) return;
      snack(context, '发帖成功');
      Navigator.pop(context, tid);
    } catch (e) {
      if (mounted) {
        setState(() {
          _publishing = false;
          _status = '';
        });
        snack(context, '发帖失败：${friendlyError(e)}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(
          context,
          '发帖',
          actions: [
            PrismTextButton(
              onPressed: _publishing ? null : _publish,
              child: Text(
                _publishing ? _status : '发布',
                style: const TextStyle(
                  color: Color(kRed),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            PrismCard(
              margin: EdgeInsets.zero,
              child: PrismListTile(
                leading: const Icon(Icons.forum_outlined, color: Color(kRed)),
                title: Text(_zone == null ? '选择专区' : _zone!.name),
                subtitle: const Text('帖子将发布到该专区'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final picked = await showModalBottomSheet<Zone>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => SafeArea(
                      child: SizedBox(
                        height: MediaQuery.of(context).size.height * 0.7,
                        child: Column(
                          children: [
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '选择专区',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: _zones.isEmpty
                                  ? const Center(child: Text('专区加载中…'))
                                  : ListView.builder(
                                      itemCount: _zones.length,
                                      itemBuilder: (_, n) {
                                        final z = _zones[n];
                                        return PrismListTile(
                                          leading: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            child: netImg(z.logo, w: 36, h: 36),
                                          ),
                                          title: Text(z.name),
                                          subtitle: z.count.isEmpty
                                              ? null
                                              : Text(z.count),
                                          onTap: () =>
                                              Navigator.pop(context, z),
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                  if (picked != null && mounted) {
                    setState(() => _zone = picked);
                  }
                },
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _titleCtrl,
              maxLength: 80,
              decoration: const InputDecoration(
                hintText: '标题',
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                  borderSide: BorderSide.none,
                ),
              ),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contentCtrl,
              minLines: 8,
              maxLines: 20,
              decoration: const InputDecoration(
                hintText: '说点什么…',
                filled: true,
                alignLabelWithHint: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                  borderSide: BorderSide.none,
                ),
              ),
              style: const TextStyle(fontSize: 15, height: 1.6),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                PrismIconButton(
                  icon: const Icon(Icons.emoji_emotions_outlined),
                  tooltip: '虎扑表情',
                  onPressed: () => showEmojiPicker(context, _contentCtrl),
                ),
                PrismIconButton(
                  icon: const Icon(Icons.image_outlined),
                  tooltip: '添加图片',
                  onPressed: _images.length >= 9 ? null : _pickImages,
                ),
                Text(
                  '${_images.length}/9 张图片',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF868D96),
                  ),
                ),
                const Spacer(),
                if (_status.isNotEmpty)
                  Text(
                    _status,
                    style: const TextStyle(fontSize: 12, color: Color(kRed)),
                  ),
              ],
            ),
            if (_images.isNotEmpty) ...[
              const SizedBox(height: 10),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: _images.length,
                itemBuilder: (_, n) => Stack(
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          Uint8List.fromList(_images[n]),
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: PrismInkWell(
                        onTap: () => setState(() => _images.removeAt(n)),
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            PrismFilledButton(
              onPressed: _publishing ? null : _publish,
              style: PrismFilledButton.styleFrom(
                backgroundColor: const Color(kRed),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(_publishing ? _status : '发布帖子'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- 投篮热图（官方 14 分区半场，750×616 坐标系） ----------
class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot(this.color, this.label);
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      );
}

class HotMap extends StatelessWidget {
  final List<Map<String, String>> zones;
  const HotMap(this.zones, {super.key});
  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: AspectRatio(
        aspectRatio: 750 / 616,
        child: CustomPaint(painter: _HotMapPainter(zones)),
      ),
    );
  }
}

class _HotMapPainter extends CustomPainter {
  final List<Map<String, String>> zones;
  _HotMapPainter(this.zones);

  Map<String, String>? _zone(int index) {
    for (final z in zones) {
      if (i(z['area']) == index + 1) return z;
    }
    return index < zones.length ? zones[index] : null;
  }

  Color _fill(Map<String, String>? z) {
    if (z == null) return const Color(0xFFE6E8EB);
    // 优先用接口下发的官方颜色（color 字段），此前被忽略、只按
    // level 猜色，与官方不一致；无 color 时才按 level 回退。
    final hex = (z['color'] ?? '').replaceAll('#', '').trim();
    if (hex.length == 6 || hex.length == 8) {
      final v = int.tryParse(hex, radix: 16);
      if (v != null) return Color(hex.length == 6 ? 0xFF000000 | v : v);
    }
    return switch (z['level']) {
      '1' => const Color(0xFFFF781F),
      '3' => const Color(0xFF45B5F5),
      _ => const Color(0xFFFFD600),
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final sx = size.width / 750;
    final sy = size.height / 616;
    Offset pt(double x, double y) => Offset(x * sx, y * sy);
    Path poly(List<(double, double)> points) {
      final path = Path()..moveTo(points.first.$1 * sx, points.first.$2 * sy);
      for (final p in points.skip(1)) {
        path.lineTo(p.$1 * sx, p.$2 * sy);
      }
      return path..close();
    }

    // 扇形分区（以篮筐 375,80 为圆心，左右严格对称、无缝拼接）：
    // 此前手绘贝塞尔路径左右不对称、区域间有白缝与重叠，显示错误。
    // 0 篮下圆 r125；1/2/3 近框环 r125-235；4-8 中距离环 r235-340；
    // 10/11/12 三分外扇区；9/13 底角三分矩形。
    Path sector(double r1, double r2, double a1, double a2) {
      Rect rect(double r) =>
          Rect.fromLTWH((375 - r) * sx, (80 - r) * sy, 2 * r * sx, 2 * r * sy);
      final path = Path()
        ..arcTo(rect(r2), a1 * math.pi / 180, (a2 - a1) * math.pi / 180, true)
        ..arcTo(rect(r1), a2 * math.pi / 180, (a1 - a2) * math.pi / 180, false)
        ..close();
      return path;
    }

    final paths = <(int, Path)>[
      (10, sector(340, 900, 110, 190)),
      (11, sector(340, 900, 70, 110)),
      (12, sector(340, 900, -10, 70)),
      (8, sector(235, 340, 144, 200)),
      (7, sector(235, 340, 108, 144)),
      (6, sector(235, 340, 72, 108)),
      (5, sector(235, 340, 36, 72)),
      (4, sector(235, 340, -20, 36)),
      (1, sector(125, 235, 120, 215)),
      (2, sector(125, 235, 60, 120)),
      (3, sector(125, 235, -35, 60)),
      (9, poly([(0, 0), (65, 0), (65, 113), (0, 113)])),
      (13, poly([(750, 0), (750, 113), (685, 113), (685, 0)])),
      (
        0,
        Path()
          ..addOval(
            Rect.fromLTWH(
                (375 - 125) * sx, (80 - 125) * sy, 250 * sx, 250 * sy),
          ),
      ),
    ];
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white.withValues(alpha: .92);
    for (final (idx, path) in paths) {
      canvas.drawPath(path, Paint()..color = _fill(_zone(idx)));
      canvas.drawPath(path, stroke);
    }
    // 球场白线
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = Colors.white.withValues(alpha: .88);
    canvas.drawRect(Rect.fromLTWH(255 * sx, 0, 240 * sx, 285 * sy), line);
    canvas.drawOval(
      Rect.fromLTWH((375 - 90) * sx, (285 - 90) * sy, 180 * sx, 180 * sy),
      line,
    );
    canvas.drawLine(
      pt(330, 52),
      pt(420, 52),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = Colors.white,
    );
    canvas.drawOval(
      Rect.fromLTWH((375 - 14) * sx, (70 - 14) * sy, 28 * sx, 28 * sy),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
    // 区域标注
    const labels = <(int, double, double, double)>[
      (0, 375, 150, 11.5),
      (1, 219, 170, 11),
      (2, 375, 262, 11),
      (3, 531, 170, 11),
      (4, 648, 169, 10.5),
      (5, 544, 312, 11),
      (6, 375, 367, 11),
      (7, 206, 312, 11),
      (8, 102, 169, 10.5),
      (9, 33, 56, 8.5),
      (10, 128, 495, 11.5),
      (11, 375, 540, 11.5),
      (12, 622, 495, 11.5),
      (13, 717, 56, 8.5),
    ];
    final scale = (size.width / 345).clamp(0.78, 1.12);
    for (final (idx, lx, ly, fontSize) in labels) {
      final z = _zone(idx);
      if (z == null) continue;
      void drawText(String text, double y, double sizePx, FontWeight weight) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontSize: sizePx * scale,
              fontWeight: weight,
              color: const Color(0xFF1A1C24),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(
          canvas,
          Offset(lx * sx - painter.width / 2, y * sy - painter.height / 2),
        );
      }

      drawText(z['fgp'] ?? '', ly - 9, fontSize, FontWeight.w800);
      drawText(
        '${z['fgm']}/${z['fgs']}',
        ly + 14,
        fontSize - 1.5,
        FontWeight.w500,
      );
    }
  }

  @override
  bool shouldRepaint(_HotMapPainter old) => old.zones != zones;
}


// ---------- 我的主队 ----------
/// 已选主队：[{name, league, teamId, logo}]，本地持久化
List<Map<String, String>> myTeams() {
  final raw = Store.data['myTeams'];
  if (raw is! List) return [];
  return raw
      .whereType<Map>()
      .map((e) => {
            'name': '${e['name'] ?? ''}',
            'league': '${e['league'] ?? ''}',
            'teamId': '${e['teamId'] ?? ''}',
            'logo': '${e['logo'] ?? ''}',
          })
      .where((e) => e['name']!.isNotEmpty)
      .toList();
}

void saveMyTeams(List<Map<String, String>> teams) {
  Store.data['myTeams'] = teams;
  Store.save();
}

/// 主队新闻：篮球走球队专区 newData，足球/无 teamId 走关键词搜索
Future<List<Post>> myTeamNews(Map<String, String> team,
    {int page = 1}) async {
  final league = team['league'] ?? '';
  final teamId = team['teamId'] ?? '';
  if ((league == 'nba' || league == 'cba') && teamId.isNotEmpty) {
    if (page > 1) return <Post>[];
    try {
      final entry = await ExtraApi.teamEntry(league, teamId);
      final news = (entry['news'] as List?)?.cast<Post>() ?? <Post>[];
      if (news.isNotEmpty) return news;
    } catch (_) {}
  }
  return HupuApi.search(team['name'] ?? '', page: page);
}

class MyTeamPickPage extends StatefulWidget {
  const MyTeamPickPage({super.key});
  @override
  State<MyTeamPickPage> createState() => _MyTeamPickPageState();
}

class _MyTeamPickPageState extends State<MyTeamPickPage> {
  // (leagueId, 名称, dataId) 与 ExtraApi.leagues 对齐
  static const _leagues = [
    ('nba', 'NBA', 0),
    ('cba', 'CBA', 235),
    ('epl', '英超', 1),
    ('spain', '西甲', 3),
    ('italy', '意甲', 2),
    ('germany', '德甲', 4),
    ('france', '法甲', 10),
  ];
  final Map<String, List<Map<String, String>>> _teams = {};
  final Map<String, Object> _errors = {};
  late List<Map<String, String>> _selected;

  @override
  void initState() {
    super.initState();
    _selected = myTeams();
    for (final (id, label, dataId) in _leagues) {
      _loadLeague(id, label, dataId);
    }
  }

  Future<void> _loadLeague(String id, String label, int dataId) async {
    try {
      final st = await ExtraApi.standings(id, label, dataId);
      final seen = <String>{};
      final rows = <Map<String, String>>[];
      for (final g in l(st['groups'])) {
        for (final r in l(m(g)['rows'])) {
          final row = m(r);
          final name = s(row['name']).trim();
          if (name.isEmpty || !seen.add(name)) continue;
          var teamId = s(row['teamId']);
          if (teamId.isEmpty && (id == 'nba' || id == 'cba')) {
            teamId = ExtraApi.resolveTeam(name, id)?.$2 ?? '';
          }
          rows.add({
            'name': name,
            'league': id,
            'teamId': teamId,
            'logo': s(row['logo']),
          });
        }
      }
      if (mounted) setState(() => _teams[id] = rows);
    } catch (e) {
      if (mounted) setState(() => _errors[id] = e);
    }
  }

  bool _isSel(Map<String, String> t) => _selected.any(
      (e) => e['name'] == t['name'] && e['league'] == t['league']);

  void _toggle(Map<String, String> t) {
    setState(() {
      if (_isSel(t)) {
        _selected.removeWhere(
            (e) => e['name'] == t['name'] && e['league'] == t['league']);
      } else {
        _selected = [..._selected, t];
      }
    });
    saveMyTeams(_selected);
  }

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      appBar: topBar(context, '选择主队'),
      body: wideCenter(
        ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _selected.isEmpty
                    ? '可多选，选好后首页「我的主队」只看主队新闻'
                    : '已选：${_selected.map((e) => e['name']).join('、')}',
              ),
            ),
            for (final (id, label, dataId) in _leagues) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              if (_errors.containsKey(id))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    const Expanded(child: Text('球队列表加载失败')),
                    PrismTextButton(
                      onPressed: () {
                        setState(() => _errors.remove(id));
                        _loadLeague(id, label, dataId);
                      },
                      child: const Text('重试'),
                    ),
                  ]),
                )
              else if (!_teams.containsKey(id))
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: PrismLinearProgress(),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in _teams[id]!)
                        FilterChip(
                          avatar: t['logo']!.isEmpty
                              ? null
                              : PrismAvatar(
                                  backgroundImage:
                                      NetImageProvider(t['logo']!),
                                  backgroundColor: Colors.transparent,
                                ),
                          label: Text(t['name']!),
                          selected: _isSel(t),
                          selectedColor: const Color(kRed),
                          labelStyle: TextStyle(
                            color: _isSel(t) ? Colors.white : null,
                            fontWeight: FontWeight.w600,
                          ),
                          checkmarkColor: Colors.white,
                          onSelected: (_) => _toggle(t),
                        ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 24),
          ],
        ),
        maxWidth: 880,
      ),
    );
  }
}

// ---------- 比赛提醒推送（克制版，本地通知） ----------
// 只推两类：主队/关注球队开赛前 10 分钟、完赛比分。
// 不推新闻/热榜/广告。设置每类可关，夜间免打扰与只提醒主队默认开。
// 安卓开赛提醒走原生 AlarmManager（关掉 App 也能提醒）；
// 完赛比分与桌面端靠 App 运行期间定时检查（无服务器推送）。
Timer? _notifyTimer;

bool get _notifyKickoff => Store.data['notifyKickoff'] != false;
bool get _notifyFinal => Store.data['notifyFinal'] != false;
bool get _notifyMyTeamOnly => Store.data['notifyMyTeamOnly'] != false;
bool get _notifyNightDnd => Store.data['notifyNightDnd'] != false;

bool _inNightDnd(DateTime t) =>
    _notifyNightDnd && (t.hour >= 23 || t.hour < 8);

/// 主队名匹配：赛程队名与选队名可能带城市/简称差异，做双向包含。
bool _isMyTeamMatch(MatchItem match) {
  final teams = myTeams();
  if (teams.isEmpty) return false;
  for (final side in match.sides) {
    final name = side['name'] ?? '';
    if (name.isEmpty) continue;
    for (final team in teams) {
      final tn = team['name'] ?? '';
      if (tn.isNotEmpty && (name.contains(tn) || tn.contains(name))) {
        return true;
      }
    }
  }
  return false;
}

Future<List<MatchItem>> _notifyMatches() async {
  final tags = <String>{};
  if (_notifyMyTeamOnly) {
    for (final team in myTeams()) {
      switch (team['league']) {
        case 'nba':
          tags.add('nba');
        case 'cba':
          tags.add('cba');
        case 'epl':
        case 'spain':
        case 'italy':
        case 'germany':
        case 'france':
          tags.add('epl');
      }
    }
    if (tags.isEmpty) return const [];
  } else {
    tags.addAll(['nba', 'cba', 'epl']);
  }
  final out = <MatchItem>[];
  final seen = <String>{};
  for (final tag in tags) {
    try {
      final days = await HupuApi.schedule(tag);
      for (final (_, matches) in days) {
        for (final match in matches) {
          if (match.id.isEmpty || !seen.add(match.id)) continue;
          if (_notifyMyTeamOnly && !_isMyTeamMatch(match)) continue;
          out.add(match);
        }
      }
    } catch (_) {}
  }
  return out;
}

String _matchTitle(MatchItem match) {
  final names =
      match.sides.map((e) => e['name'] ?? '').where((e) => e.isNotEmpty);
  return names.length >= 2 ? names.take(2).join(' vs ') : match.competition;
}

Future<void> _showLocalNotification(String title, String body) async {
  try {
    if (Platform.isAndroid) {
      await nativeChannel.invokeMethod('showNotification', {
        'title': title,
        'body': body,
        'id': (title + body).hashCode & 0x7fffffff,
      });
    } else if (Platform.isMacOS) {
      String esc(String v) => v.replaceAll('\\', '').replaceAll('"', "'");
      await Process.start('osascript', [
        '-e',
        'display notification "${esc(body)}" with title "${esc(title)}"',
      ]);
    } else if (Platform.isWindows) {
      String esc(String v) => v.replaceAll("'", "''");
      await Process.start('powershell', [
        '-NoProfile',
        '-Command',
        "[void][System.Reflection.Assembly]::LoadWithPartialName('System.Windows.Forms');"
            "\$n=New-Object System.Windows.Forms.NotifyIcon;"
            "\$n.Icon=[System.Drawing.SystemIcons]::Information;"
            "\$n.Visible=\$true;"
            "\$n.ShowBalloonTip(6000,'${esc(title)}','${esc(body)}',"
            "[System.Windows.Forms.ToolTipIcon]::Info);"
            "Start-Sleep -Seconds 7;\$n.Dispose()",
      ]);
    }
  } catch (_) {}
}

/// 刷新提醒：重排安卓开赛闹钟 + 检查刚完赛/即将开赛（桌面与完赛）。
Future<void> refreshMatchNotify() async {
  if (!_notifyKickoff && !_notifyFinal) {
    if (Platform.isAndroid) {
      try {
        await nativeChannel.invokeMethod('cancelNotifications');
      } catch (_) {}
    }
    return;
  }
  final matches = await _notifyMatches();
  if (matches.isEmpty) return;
  final now = DateTime.now();

  if (_notifyKickoff && Platform.isAndroid) {
    final alarms = <Map<String, Object>>[];
    for (final match in matches) {
      final start = match.startTime;
      if (start == null) continue;
      final at = start.subtract(const Duration(minutes: 10));
      if (!at.isAfter(now)) continue;
      if (_inNightDnd(at)) continue;
      alarms.add({
        'id': match.id.hashCode & 0x7fffffff,
        'at': at.millisecondsSinceEpoch,
        'title': '比赛提醒',
        'body': '${_matchTitle(match)} 10分钟后开赛',
      });
      if (alarms.length >= 30) break;
    }
    try {
      await nativeChannel.invokeMethod('scheduleNotifications', alarms);
    } catch (_) {}
  }

  // App 运行期间：开赛前 10 分钟窗口内补提醒（桌面端主要靠这条，
  // 安卓与闹钟用同一去重键防重复）；完赛后提醒比分。
  final notified = List<String>.from(Store.data['notifiedMatches'] ?? []);
  var changed = false;
  for (final match in matches) {
    final start = match.startTime;
    if (_notifyKickoff && start != null) {
      final diff = start.difference(now);
      final key = 'kickoff:${match.id}';
      if (diff.inMinutes >= 0 &&
          diff.inMinutes <= 10 &&
          !notified.contains(key) &&
          !_inNightDnd(now)) {
        notified.add(key);
        changed = true;
        // 安卓已排闹钟时不重复弹（闹钟可能已响或即将响）
        if (!Platform.isAndroid) {
          await _showLocalNotification(
              '比赛提醒', '${_matchTitle(match)} 10分钟后开赛');
        }
      }
    }
    if (_notifyFinal) {
      final finished = match.statusDesc.contains('结束') ||
          match.statusDesc.contains('完场') ||
          match.statusDesc.contains('已结束');
      final key = 'final:${match.id}';
      final recent = start != null &&
          now.difference(start).inHours >= 0 &&
          now.difference(start).inHours <= 8;
      if (finished && recent && !notified.contains(key)) {
        notified.add(key);
        changed = true;
        if (!_inNightDnd(now) && match.sides.length >= 2) {
          final a = match.sides[0];
          final b = match.sides[1];
          await _showLocalNotification(
            '比赛结束',
            '${a['name']} ${a['score']}:${b['score']} ${b['name']}',
          );
        }
      }
    }
  }
  if (changed) {
    Store.data['notifiedMatches'] =
        notified.length > 200 ? notified.sublist(notified.length - 200) : notified;
    Store.save();
  }
}

void startMatchNotify() {
  // 启动后稍等网络与主队数据就绪再排提醒；之后每 5 分钟检查一次
  // 完赛比分与新赛程（克制频率，不做高频轮询）。
  Future<void>.delayed(const Duration(seconds: 8), refreshMatchNotify);
  _notifyTimer?.cancel();
  _notifyTimer = Timer.periodic(
      const Duration(minutes: 5), (_) => refreshMatchNotify());
}

/// 通知权限申请引导：安卓弹系统授权，被拒后引导去系统设置。
Future<void> requestNotifyPermission(BuildContext context) async {
  if (!Platform.isAndroid) {
    snack(context, '桌面端比赛提醒随 App 运行推送，无需额外授权');
    return;
  }
  var granted = false;
  try {
    granted =
        await nativeChannel.invokeMethod<bool>('requestNotificationPermission') ??
            false;
  } catch (_) {}
  if (!context.mounted) return;
  if (granted) {
    snack(context, '通知权限已开启，比赛提醒将按设置推送');
    refreshMatchNotify();
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => PrismAlertDialog(
      title: const Text('开启通知权限'),
      content: const Text(
          '比赛提醒需要通知权限。只推主队开赛与完赛比分，不推新闻广告。\n\n如已拒绝授权，请到系统设置里为 HupuHub 开启通知。'),
      actions: [
        PrismTextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('暂不开启')),
        PrismFilledButton(
          onPressed: () async {
            Navigator.pop(context);
            try {
              await nativeChannel.invokeMethod('openNotificationSettings');
            } catch (_) {}
          },
          child: const Text('去系统设置'),
        ),
      ],
    ),
  );
}
