part of '../main.dart';

class MatchPage extends StatefulWidget {
  final MatchItem match;
  const MatchPage(this.match, {super.key});
  @override
  State<MatchPage> createState() => _MatchPageState();
}

class _MatchPageState extends State<MatchPage> {
  Map<String, dynamic> _d = {};
  List<Post> _discuss = [];
  bool _loading = true;
  Object? _error;
  int _tab = 0;
  int _scoreTeam = 0;
  int _boSel = 0;
  String _awayRank = '';
  String _homeRank = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.match.live) {
      _timer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _load(silent: true),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final d = await HupuApi.matchDetail(widget.match);
      if (!mounted) return;
      setState(() {
        _d = d;
        _loading = false;
        if (s(d['awayRank']).isNotEmpty) _awayRank = s(d['awayRank']);
        if (s(d['homeRank']).isNotEmpty) _homeRank = s(d['homeRank']);
      });
      // 官方比分牌队名下客/主排名：matchInfo 排名常为空，球队页 header 补齐
      if (widget.match.isBasketball &&
          (_awayRank.isEmpty || _homeRank.isEmpty)) {
        Future<String> rankOf(String name) async {
          try {
            final r = ExtraApi.resolveTeam(
              name,
              widget.match.league.toLowerCase(),
            );
            if (r == null) return '';
            final e = await ExtraApi.teamEntry(r.$1, r.$2);
            final h = m(e['header']);
            final rank = s(h['rank']);
            if (rank.isEmpty || rank == '0') return '';
            final area = s(h['area']).toUpperCase();
            if (area == 'E') return '东部第$rank';
            if (area == 'W') return '西部第$rank';
            return '第$rank';
          } catch (_) {
            return '';
          }
        }

        final ranks = await Future.wait([
          _awayRank.isEmpty ? rankOf(s(d['awayName'])) : Future.value(''),
          _homeRank.isEmpty ? rankOf(s(d['homeName'])) : Future.value(''),
        ]);
        if (mounted) {
          setState(() {
            if (ranks[0].isNotEmpty) _awayRank = ranks[0];
            if (ranks[1].isNotEmpty) _homeRank = ranks[1];
          });
        }
      }
      if (_discuss.isEmpty) {
        try {
          final q = '${s(d['awayName'])} ${s(d['homeName'])}';
          final posts = await HupuApi.search(q);
          if (mounted) setState(() => _discuss = posts);
        } catch (_) {}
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

  List<Map<String, String>> _maps(dynamic v) =>
      l(v).map((e) => m(e).map((k, val) => MapEntry(k, s(val)))).toList();

  void _openScoreItem(Map<String, String> item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ScoreItemPage(
          item,
          league: widget.match.league,
          isBasketball: widget.match.isBasketball,
        ),
      ),
    );
  }

  /// 官方能点进的都可点：阵容/BoxScore 球员 -> 评分条目或球员页
  void _openPlayer(String name, String playerId, String logo) {
    for (final it in _maps(m(_d['board'])['items'])) {
      if ((playerId.isNotEmpty && it['itemId'] == playerId) ||
          it['name'] == name) {
        _openScoreItem(it);
        return;
      }
    }
    if (playerId.isNotEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlayerPage(
            playerId,
            name: name,
            league: widget.match.league,
            logo: logo,
          ),
        ),
      );
    }
  }

  void _openTeam(String name, String logo) {
    if (name.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TeamPage(name, logo: logo, league: widget.match.league),
      ),
    );
  }

  Color _hex(String hex, Color fallback) {
    final h = hex.replaceAll('#', '').trim();
    if (h.length == 6) {
      final v = int.tryParse(h, radix: 16);
      if (v != null) return Color(0xFF000000 | v);
    }
    return fallback;
  }

  /// 虎扑评分页（官方 App 一比一）：球队切换条 + 大头像球员卡，
  /// 右侧大五星、蓝色大评分、JRs 评分人数，底部热门评论引用条。
  Widget _scoreList() {
    final board = m(_d['board']);
    final items = _maps(board['items']);
    // 未上场球员（技术统计 dnp=1）：评分页加胶囊提示，评分照常显示可点
    final dnpKeys = <String>{};
    for (final x in [..._maps(_d['awayBox']), ..._maps(_d['homeBox'])]) {
      if (x['dnp'] == '1') {
        if ((x['playerId'] ?? '').isNotEmpty) dnpKeys.add(x['playerId']!);
        if ((x['name'] ?? '').isNotEmpty) dnpKeys.add(x['name']!);
        if ((x['alias'] ?? '').isNotEmpty) dnpKeys.add(x['alias']!);
      }
    }
    bool isDnp(Map<String, String> it) =>
        dnpKeys.contains(it['itemId']) || dnpKeys.contains(it['name']);
    var groups = _maps(board['groups'])
        .where((g) => items.any((it) => it['teamId'] == g['teamId']))
        .toList();
    // 官方切换条客队在左、主队在右
    groups.sort((a, b) {
      int rank(Map<String, String> g) =>
          g['name'] == s(_d['awayName']) ? 0 : (g['name'] == s(_d['homeName']) ? 1 : 2);
      return rank(a).compareTo(rank(b));
    });
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('暂无评分数据')),
      );
    }
    String countText(String raw) {
      final n = int.tryParse(raw) ?? 0;
      if (n <= 0) return '';
      if (n >= 10000) return '${(n / 10000).toStringAsFixed(1)}万 JRs评分';
      return '${n}JRs评分';
    }

    Widget tile(Map<String, String> it) {
      return PrismCard(
        child: PrismInkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _openScoreItem(it),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Builder(
              builder: (context) {
                final dark =
                    Theme.of(context).brightness == Brightness.dark;
                final scoreColor = _hex(
                  dark
                      ? (it['scoreColorNight'] ?? '')
                      : (it['scoreColorDay'] ?? ''),
                  dark ? const Color(0xFF53D0FE) : const Color(0xFF28A4ED),
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: netImg(it['logo'] ?? '',
                              w: 62, h: 87, fit: BoxFit.cover),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      it['name'] ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (isDnp(it)) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                            color: const Color(0xFFB7BCC4)),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: const Text(
                                        '未上场',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF8A9099),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              if ((it['stats'] ?? '').isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  it['stats']!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF8A9099),
                                  ),
                                ),
                              ],
                              if ((it['label'] ?? '').isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _hex(
                                      dark
                                          ? (it['labelBgNight'] ?? '')
                                          : (it['labelBgDay'] ?? ''),
                                      const Color(kRed)
                                          .withValues(alpha: .09),
                                    ),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    it['label']!,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.25,
                                      fontWeight: FontWeight.w600,
                                      color: _hex(
                                        dark
                                            ? (it['labelTextNight'] ?? '')
                                            : (it['labelTextDay'] ?? ''),
                                        const Color(kRed),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var star = 0; star < 5; star++)
                                  Icon(
                                    Icons.star,
                                    size: 21,
                                    color: dark
                                        ? const Color(0xFF3C4046)
                                        : const Color(0xFFD8DBDF),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              it['score'] ?? '',
                              style: TextStyle(
                                fontSize: 29,
                                height: 1.1,
                                fontWeight: FontWeight.w800,
                                color: scoreColor,
                              ),
                            ),
                            if (countText(it['scoreCount'] ?? '')
                                .isNotEmpty)
                              Text(
                                countText(it['scoreCount'] ?? ''),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF8A9099),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    if ((it['hotComment'] ?? '').isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding:
                            const EdgeInsets.fromLTRB(10, 8, 8, 8),
                        decoration: BoxDecoration(
                          color: dark
                              ? const Color(0xFF2A2118)
                              : const Color(0xFFFFF6EC),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                it['hotComment']!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: dark
                                      ? const Color(0xFFD8A679)
                                      : const Color(0xFF9A5B33),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.open_in_new,
                              size: 15,
                              color: dark
                                  ? const Color(0xFFD8A679)
                                  : const Color(0xFFB07A4F),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      );
    }

    // 宽屏评分双列，窄屏单列
    Widget tiles(List<Map<String, String>> list) => LayoutBuilder(
          builder: (_, c) {
            if (c.maxWidth < 820) {
              return Column(children: list.map(tile).toList());
            }
            return Column(
              children: [
                for (var i = 0; i < list.length; i += 2)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: tile(list[i])),
                      const SizedBox(width: 4),
                      if (i + 1 < list.length)
                        Expanded(child: tile(list[i + 1]))
                      else
                        const Spacer(),
                    ],
                  ),
              ],
            );
          },
        );

    // 电竞官方评分页：全场评分对比 + 局次切换 + 两队/趣评切换
    final bos = l(board['bos'])
        .map((e) => (
              name: s(m(e)['name']),
              items: _maps(m(e)['items']),
            ))
        .where((b) => b.items.isNotEmpty)
        .toList();
    if (widget.match.isEsports && bos.isNotEmpty && groups.length >= 2) {
      final boSel = _boSel.clamp(0, bos.length - 1);
      final boItems = bos[boSel].items;
      bool isPlayer(Map<String, String> it) =>
          (it['type'] ?? '').isEmpty || it['type'] == 'player';
      // 全场聚合：同名同队跨局加权平均
      List<Map<String, String>> aggregate(String teamId) {
        final byName = <String, List<Map<String, String>>>{};
        for (final b in bos) {
          for (final it in b.items) {
            if (it['teamId'] == teamId && isPlayer(it)) {
              byName.putIfAbsent(it['name'] ?? '', () => []).add(it);
            }
          }
        }
        final out = <Map<String, String>>[];
        byName.forEach((name, list) {
          var weighted = 0.0, count = 0;
          for (final it in list) {
            final c = i(it['scoreCount']);
            weighted += (double.tryParse(it['score'] ?? '') ?? 0) * c;
            count += c;
          }
          out.add({
            ...list.first,
            'score': count == 0 ? '' : (weighted / count).toStringAsFixed(1),
            'scoreCount': '$count',
          });
        });
        out.sort((a, b) =>
            (double.tryParse(b['score'] ?? '') ?? 0)
                .compareTo(double.tryParse(a['score'] ?? '') ?? 0));
        return out;
      }

      final leftAll = aggregate(groups[0]['teamId'] ?? '');
      final rightAll = aggregate(groups[1]['teamId'] ?? '');
      final rows = leftAll.length > rightAll.length
          ? leftAll.length
          : rightAll.length;
      Widget compareCell(Map<String, String>? it, bool left) {
        if (it == null) return const Expanded(child: SizedBox());
        final score = double.tryParse(it['score'] ?? '') ?? 0;
        final color = score >= 8
            ? const Color(0xFF28A4ED)
            : (score >= 6
                ? const Color(0xFFF5A623)
                : const Color(0xFFE5484D));
        final name = Expanded(
          child: Text(
            it['name'] ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: left ? TextAlign.right : TextAlign.left,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        );
        final badge = Container(
          width: 44,
          padding: const EdgeInsets.symmetric(vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            it['score'] ?? '',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.w800, color: color),
          ),
        );
        return Expanded(
          child: PrismInkWell(
            onTap: () => _openScoreItem(it),
            child: Row(
              children: left
                  ? [name, const SizedBox(width: 8), badge]
                  : [badge, const SizedBox(width: 8), name],
            ),
          ),
        );
      }

      final switchLabels = [
        groups[0]['name'] ?? '',
        groups[1]['name'] ?? '',
        '趣评',
      ];
      final sel = _scoreTeam.clamp(0, switchLabels.length - 1);
      final shown = sel == 2
          ? boItems.where((it) => !isPlayer(it)).toList()
          : boItems
              .where((it) =>
                  it['teamId'] == groups[sel]['teamId'] && isPlayer(it))
              .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sectionTitle('全场评分对比'),
          PrismCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Flexible(
                              child: Text(groups[0]['name'] ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700)),
                            ),
                            const SizedBox(width: 6),
                            netImg(groups[0]['logo'] ?? '',
                                w: 26, h: 26, fit: BoxFit.contain),
                          ],
                        ),
                      ),
                      const SizedBox(
                        width: 44,
                        child: Text('VS',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF8A9099))),
                      ),
                      Expanded(
                        child: Row(
                          children: [
                            netImg(groups[1]['logo'] ?? '',
                                w: 26, h: 26, fit: BoxFit.contain),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(groups[1]['name'] ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (var r = 0; r < rows; r++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          compareCell(
                              r < leftAll.length ? leftAll[r] : null, true),
                          const SizedBox(
                            width: 44,
                            child: Icon(Icons.sports_esports,
                                size: 17, color: Color(0xFFB7BCC4)),
                          ),
                          compareCell(
                              r < rightAll.length ? rightAll[r] : null, false),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          // 局次切换（官方：第N局横排，选中红字下划线）
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 2),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var n = 0; n < bos.length; n++)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _boSel = n),
                      child: Container(
                        margin: const EdgeInsets.only(right: 22),
                        padding: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              width: 2.5,
                              color: n == boSel
                                  ? const Color(kRed)
                                  : Colors.transparent,
                            ),
                          ),
                        ),
                        child: Text(
                          bos[n].name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: n == boSel
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: n == boSel
                                ? const Color(kRed)
                                : const Color(0xFF8A9099),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // 两队 / 趣评切换条
          Builder(
            builder: (context) {
              final dark = Theme.of(context).brightness == Brightness.dark;
              return Container(
                margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: dark
                      ? const Color(0xFF17171A)
                      : const Color(0xFFF2F3F5),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  children: [
                    for (var n = 0; n < switchLabels.length; n++)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _scoreTeam = n),
                          child: Container(
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: n == sel
                                  ? (dark
                                      ? const Color(0xFF26262B)
                                      : Colors.white)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (n < 2) ...[
                                  netImg(groups[n]['logo'] ?? '',
                                      w: 24, h: 24, fit: BoxFit.contain),
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child: Text(
                                    switchLabels[n],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: n == sel
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                      color: n == sel
                                          ? (dark
                                              ? Colors.white
                                              : const Color(0xFF111318))
                                          : const Color(0xFF8A9099),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          if (shown.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('暂无评分数据')),
            )
          else
            tiles(shown),
        ],
      );
    }

    if (groups.length < 2) return tiles(items);
    final sel = _scoreTeam.clamp(0, groups.length - 1);
    final teamItems =
        items.where((it) => it['teamId'] == groups[sel]['teamId']).toList();
    final used = items
        .where((it) => groups.any((g) => g['teamId'] == it['teamId']))
        .map((it) => it['bizNo'])
        .toSet();
    final rest = items.where((it) => !used.contains(it['bizNo'])).toList();
    return Column(
      children: [
        // 官方球队切换条：灰底，选中白底黑字，未选中灰字
        Builder(
          builder: (context) {
            final dark = Theme.of(context).brightness == Brightness.dark;
            return Container(
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: dark
                    ? const Color(0xFF17171A)
                    : const Color(0xFFF2F3F5),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                children: [
                  for (var n = 0; n < groups.length; n++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _scoreTeam = n),
                        child: Container(
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: n == sel
                                ? (dark
                                    ? const Color(0xFF26262B)
                                    : Colors.white)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              netImg(groups[n]['logo'] ?? '',
                                  w: 24, h: 24, fit: BoxFit.contain),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  groups[n]['name'] ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: n == sel
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    color: n == sel
                                        ? (dark
                                            ? Colors.white
                                            : const Color(0xFF111318))
                                        : const Color(0xFF8A9099),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        tiles(teamItems),
        if (rest.isNotEmpty) ...[
          sectionTitle('其他'),
          tiles(rest),
        ],
      ],
    );
  }

  /// 比赛技术统计（官方 App 写法）：姓氏短名（alias）不截断、名字前不加
  /// “首发”二字；前五首发橙色球衣号、替补浅蓝灰球衣号、中间分隔线；
  /// 表头齐全可横滑；底部总计/命中率/本场未出场。
  Widget _boxSectionLabel(String label, bool dark) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
        color: dark ? const Color(0xFF101013) : const Color(0xFFF0F1F3),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF868D96),
          ),
        ),
      );

  Widget _boxTable(String title, List<Map<String, String>> box) {
    if (box.isEmpty) return const SizedBox.shrink();
    final boardItems = _maps(m(_d['board'])['items']);
    final played = box.where((x) => x['dnp'] != '1').toList();
    final dnp = box.where((x) => x['dnp'] == '1').toList();
    final starters = played.where((x) => x['starter'] == '首发').toList();
    final bench = played.where((x) => x['starter'] != '首发').toList();
    final ordered = [...starters, ...bench];
    String shortName(Map<String, String> x) {
      final alias = (x['alias'] ?? '').trim();
      if (alias.isNotEmpty) return alias;
      final name = x['name'] ?? '';
      final parts = name.split(RegExp(r'[-·]'));
      return parts.length > 1 ? parts.last : name;
    }

    int num(String? v) => int.tryParse((v ?? '').trim()) ?? 0;
    (int, int) madeAtt(String? v) {
      final parts = (v ?? '').split(RegExp(r'[-/]'));
      if (parts.length != 2) return (0, 0);
      return (num(parts[0]), num(parts[1]));
    }

    String sumKey(String k) =>
        '${ordered.fold(0, (a, x) => a + num(x[k]))}';
    String sumPair(String k) {
      var made = 0, att = 0;
      for (final x in ordered) {
        final (m1, a1) = madeAtt(x[k]);
        made += m1;
        att += a1;
      }
      return '$made-$att';
    }

    String pct(String k) {
      var made = 0, att = 0;
      for (final x in ordered) {
        final (m1, a1) = madeAtt(x[k]);
        made += m1;
        att += a1;
      }
      if (att == 0) return '-';
      return '${(made * 100 / att).toStringAsFixed(1)}%';
    }

    const headers = [
      '球员', '时间', '得分', '篮板', '助攻', '投篮', '三分', '罚球',
      '抢断', '盖帽', '失误', '犯规', '正负', '评分',
    ];
    const widths = <double>[
      124, 56, 44, 44, 44, 58, 58, 58, 44, 44, 44, 44, 48, 48,
    ];
    List<String> cells(Map<String, String> x) => [
          shortName(x),
          x['mins'] ?? '',
          x['pts'] ?? '',
          x['reb'] ?? '',
          x['ast'] ?? '',
          (x['fg'] ?? '').replaceAll('/', '-'),
          (x['tp'] ?? '').replaceAll('/', '-'),
          (x['ft'] ?? '').replaceAll('/', '-'),
          x['stl'] ?? '',
          x['blk'] ?? '',
          x['to'] ?? '',
          x['pf'] ?? '',
          x['pm'] ?? '',
          x['score'] ?? '',
        ];
    final totalCells = [
      '总计', '-', sumKey('pts'), sumKey('reb'), sumKey('ast'),
      sumPair('fg'), sumPair('tp'), sumPair('ft'), sumKey('stl'),
      sumKey('blk'), sumKey('to'), sumKey('pf'), '', '',
    ];
    final pctCells = [
      '命中率', '', '', '', '', pct('fg'), pct('tp'), pct('ft'),
      '', '', '', '', '', '',
    ];

    void openPlayer(Map<String, String> x) {
      for (final it in boardItems) {
        if (it['itemId'] == x['playerId'] || it['name'] == x['name']) {
          _openScoreItem(it);
          return;
        }
      }
      if ((x['playerId'] ?? '').isNotEmpty) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PlayerPage(
              x['playerId']!,
              name: x['name'] ?? '',
              league: widget.match.league,
              logo: x['logo'] ?? '',
            ),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sectionTitle(title),
        PrismCard(
          child: Builder(
            builder: (context) {
              final dark = Theme.of(context).brightness == Brightness.dark;
              final zebra = dark
                  ? const Color(0xFF17171A)
                  : const Color(0xFFF5F6F8);
              Widget jersey(String number, bool starter, {bool grey = false}) => ClipPath(
                    clipper: const _JerseyClipper(),
                    child: Container(
                      width: 30,
                      height: 26,
                      alignment: Alignment.center,
                      color: grey
                          ? (dark
                              ? const Color(0xFF2A2A2E)
                              : const Color(0xFFE3E6EA))
                          : starter
                              ? const Color(0xFFF08A1D)
                              : (dark
                                  ? const Color(0xFF3A424E)
                                  : const Color(0xFFD7DEE8)),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          number,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1,
                            fontWeight: FontWeight.w800,
                            color: grey
                                ? const Color(0xFF9AA1AA)
                                : starter
                                    ? Colors.white
                                    : (dark
                                        ? const Color(0xFFD7DEE8)
                                        : const Color(0xFF4A5568)),
                          ),
                        ),
                      ),
                    ),
                  );
              Widget row(List<String> cs,
                  {Map<String, String>? player,
                  bool header = false,
                  bool bold = false,
                  bool grey = false,
                  Color? bg}) {
                return PrismInkWell(
                  onTap: player == null ? null : () => openPlayer(player),
                  child: Container(
                    color: bg,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        for (var c = 0; c < headers.length; c++)
                          SizedBox(
                            width: widths[c],
                            height: 38,
                            child: c == 0 && player != null
                                ? Row(
                                    children: [
                                      jersey(player['number'] ?? '',
                                          player['starter'] == '首发',
                                          grey: grey),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          cs[c],
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                              color: grey
                                                  ? const Color(0xFF9AA1AA)
                                                  : null),
                                        ),
                                      ),
                                    ],
                                  )
                                : Align(
                                    alignment: c == 0
                                        ? Alignment.centerLeft
                                        : Alignment.center,
                                    child: Text(
                                      cs[c],
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: header ? 12.5 : 13.5,
                                        fontWeight: header || bold
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: grey
                                            ? const Color(0xFF9AA1AA)
                                            : null,
                                      ),
                                    ),
                                  ),
                          ),
                      ],
                    ),
                  ),
                );
              }

              final tableWidth =
                  widths.fold(0.0, (a, b) => a + b) + 24;
              return LayoutBuilder(
                builder: (_, c) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: SizedBox(
                    width: tableWidth < c.maxWidth ? c.maxWidth : tableWidth,
                    child: Column(
                      children: [
                        row(headers, header: true),
                        if (starters.isNotEmpty)
                          _boxSectionLabel('首发', dark),
                        for (var r = 0; r < starters.length; r++)
                          row(cells(starters[r]),
                              player: starters[r],
                              bg: r.isOdd ? zebra : null),
                        if (bench.isNotEmpty) _boxSectionLabel('替补', dark),
                        for (var r = 0; r < bench.length; r++)
                          row(cells(bench[r]),
                              player: bench[r],
                              bg: r.isOdd ? zebra : null),
                        row(totalCells, bold: true, bg: zebra),
                        row(pctCells),
                        if (dnp.isNotEmpty) ...[
                          _boxSectionLabel('未上场', dark),
                          for (final x in dnp)
                            row(
                              [
                                shortName(x),
                                'DNP',
                                ...List.filled(headers.length - 3, '-'),
                                '未上场',
                              ],
                              player: x,
                              grey: true,
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final match = widget.match;
    final quarter = m(_d['quarter']);
    final esport = match.isEsports;
    // 篮球去掉无数据的实时胜率；电竞只保留虎扑评分和讨论
    final tabs = esport
        ? ['虎扑评分', '讨论']
        : ['战报', '虎扑评分', '统计', '讨论', '直播'];
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(
          context,
          s(_d['competition']).isEmpty
              ? match.competition
              : s(_d['competition']),
        ),
        body: _loading
            ? skeletonList()
            : _error != null
                ? errorRetry(_error!, _load)
                : Column(
                    children: [
                      // 比分牌（官方 App 一比一）：两队图标在两边、比分在中间，
                      // 已结束与日期在比分中间上方，客/主排名在队名下方；
                      // 比分牌固定，左右滑只滑下方标签内容
                      Builder(
                        builder: (context) {
                          Widget side(String nameK, String logoK,
                              String rank, String tag) {
                            return Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () =>
                                    _openTeam(s(_d[nameK]), s(_d[logoK])),
                                child: Column(
                                  children: [
                                    netImg(s(_d[logoK]),
                                        w: 54, h: 54, fit: BoxFit.contain),
                                    const SizedBox(height: 6),
                                    Text(
                                      s(_d[nameK]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      rank.isEmpty ? tag : '$tag/$rank',
                                      maxLines: 1,
                                      style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF8A919E)),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }

                          Widget scoreText(String scoreK, String otherK) {
                            final win =
                                (int.tryParse(s(_d[scoreK])) ?? 0) >
                                    (int.tryParse(s(_d[otherK])) ?? 0);
                            return RollingNumber(
                              s(_d[scoreK]).isEmpty ? '-' : s(_d[scoreK]),
                              style: TextStyle(
                                fontSize: 34,
                                height: 1.1,
                                fontWeight: FontWeight.w700,
                                color: win
                                    ? Colors.white
                                    : const Color(0xFF9AA3B2),
                              ),
                            );
                          }

                          final dt = DateTime.tryParse(s(_d['matchTime'])) ??
                              widget.match.startTime;
                          final dateText = dt == null
                              ? ''
                              : '${dt.month}月${dt.day}日';
                          final timeText = dt == null
                              ? ''
                              : '${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
                          return Container(
                            padding:
                                const EdgeInsets.fromLTRB(16, 18, 16, 16),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color(0xFF232838),
                                  Color(0xFF12151F),
                                  Color(0xFF0B0D14),
                                ],
                                stops: [0, 0.55, 1],
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                side('awayName', 'awayLogo', _awayRank, '客'),
                                Expanded(
                                  flex: 2,
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 14),
                                    child: Column(
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            if (match.live) ...[
                                              Container(
                                                width: 7,
                                                height: 7,
                                                decoration:
                                                    const BoxDecoration(
                                                  color: Color(kRed),
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                            ],
                                            Text(
                                              s(_d['statusDesc']),
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: match.live
                                                    ? const Color(kRed)
                                                    : const Color(
                                                        0xFFD6DAE1),
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            scoreText(
                                                'awayScore', 'homeScore'),
                                            const SizedBox(width: 8),
                                            Column(
                                              children: [
                                                if (dateText.isNotEmpty)
                                                  Text(
                                                    dateText,
                                                    style: const TextStyle(
                                                      fontSize: 12.5,
                                                      color:
                                                          Color(0xFF9AA3B2),
                                                    ),
                                                  ),
                                                if (timeText.isNotEmpty)
                                                  Text(
                                                    timeText,
                                                    style: const TextStyle(
                                                      fontSize: 12.5,
                                                      color:
                                                          Color(0xFF9AA3B2),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(width: 8),
                                            scoreText(
                                                'homeScore', 'awayScore'),
                                          ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                side('homeName', 'homeLogo', _homeRank, '主'),
                              ],
                            ),
                          );
                        },
                      ),
                      officialTabs(
                        labels: tabs,
                        selected: _tab,
                        selectedBlack: true,
                        onTap: (n) => setState(() => _tab = n),
                      ),
                      Expanded(
                        child: TabSwipe(
                          onPrev: () {
                            if (_tab > 0) setState(() => _tab--);
                          },
                          onNext: () {
                            if (_tab < tabs.length - 1) setState(() => _tab++);
                          },
                          child: PrismRefresh(
                            onRefresh: _load,
                            color: const Color(kRed),
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.only(bottom: 112),
                              children: [
                                if (esport && _tab == 0) ...[
                                  _scoreList(),
                                ] else if (esport) ...[
                                  sectionTitle('相关讨论'),
                                  if (_discuss.isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(24),
                                      child: Center(child: Text('暂无讨论')),
                                    )
                                  else
                                    ..._discuss.map((post) => PostCard(post)),
                                ] else if (_tab == 0) ...[
                                  if (s(_d['meta']).isNotEmpty ||
                                      s(_d['raterText']).isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          16, 12, 16, 0),
                                      child: Text(
                                        [
                                          s(_d['meta']),
                                          s(_d['raterText']),
                                        ]
                                            .where((e) => e.isNotEmpty)
                                            .join('  ·  '),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF8A9099),
                                        ),
                                      ),
                                    ),
                                  if (quarter.isNotEmpty) ...[
                                    sectionTitle('单节比分'),
                                    dataTable(
                                      ['球队', ...l(quarter['labels']).map(s)],
                                      [
                                        [
                                          s(_d['awayName']),
                                          ...l(quarter['away']).map(s)
                                        ],
                                        [
                                          s(_d['homeName']),
                                          ...l(quarter['home']).map(s)
                                        ],
                                      ],
                                      firstWidth: 72,
                                      onRowTap: (r) => _openTeam(
                                        r == 0
                                            ? s(_d['awayName'])
                                            : s(_d['homeName']),
                                        r == 0
                                            ? s(_d['awayLogo'])
                                            : s(_d['homeLogo']),
                                      ),
                                    ),
                                  ],
                                  if (s(_d['report']).isNotEmpty) ...[
                                    sectionTitle('战报'),
                                    PrismCard(
                                      child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (s(_d['reportTitle']).isNotEmpty)
                                              Text(
                                                s(_d['reportTitle']),
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            const SizedBox(height: 8),
                                            Text(
                                              s(_d['report']),
                                              style: const TextStyle(
                                                  fontSize: 15, height: 1.7),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (_maps(_d['events']).isNotEmpty) ...[
                                    sectionTitle(match.live ? '文字直播' : '比赛事件'),
                                    ..._maps(_d['events'])
                                        .reversed
                                        .take(200)
                                        .map(
                                          (e) => PrismCard(
                                            child: PrismListTile(
                                              dense: true,
                                              onTap: () =>
                                                  setState(() => _tab = 2),
                                              leading: officialBadge(
                                                  e['quarter'] ?? ''),
                                              title: Text(e['event'] ?? ''),
                                              trailing: Text(
                                                e['score'] ?? '',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                  ],
                                  if (quarter.isEmpty &&
                                      s(_d['report']).isEmpty &&
                                      _maps(_d['events']).isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(24),
                                      child: Center(child: Text('暂无战报')),
                                    ),
                                ] else if (_tab == 1) ...[
                                  _scoreList(),
                                ] else if (_tab == 2) ...[
                                  if (_maps(_d['teamStats']).isNotEmpty) ...[
                                    sectionTitle('球队统计'),
                                    PrismCard(
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    s(_d['awayName']),
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 90),
                                                Expanded(
                                                  child: Text(
                                                    s(_d['homeName']),
                                                    textAlign: TextAlign.end,
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            for (final st
                                                in _maps(_d['teamStats']))
                                              Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  vertical: 5,
                                                ),
                                                child: Row(
                                                  children: [
                                                    SizedBox(
                                                      width: 64,
                                                      child: Text(
                                                        st['away'] ?? '',
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ),
                                                    Expanded(
                                                      child: Column(
                                                        children: [
                                                          Text(
                                                            st['name'] ?? '',
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 12,
                                                              color: Color(
                                                                  0xFF868D96),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                              height: 3),
                                                          Row(
                                                            children: [
                                                              Expanded(
                                                                child:
                                                                    PrismLinearProgress(
                                                                  value: () {
                                                                    final a =
                                                                        double.tryParse(
                                                                              st['awayVal'] ?? '',
                                                                            ) ??
                                                                            0;
                                                                    final h =
                                                                        double.tryParse(
                                                                              st['homeVal'] ?? '',
                                                                            ) ??
                                                                            0;
                                                                    final total =
                                                                        a + h;
                                                                    return total ==
                                                                            0
                                                                        ? 0.5
                                                                        : a /
                                                                            total;
                                                                  }(),
                                                                  color: Color(
                                                                    0xFF868D96,
                                                                  ),
                                                                  backgroundColor:
                                                                      const Color(
                                                                              kRed)
                                                                          .withValues(
                                                                    alpha: .7,
                                                                  ),
                                                                  minHeight: 5,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    SizedBox(
                                                      width: 64,
                                                      child: Text(
                                                        st['home'] ?? '',
                                                        textAlign:
                                                            TextAlign.end,
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w700,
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
                                  ],
                                  _boxTable(
                                    '${s(_d['awayName'])}技术统计',
                                    _maps(_d['awayBox']),
                                  ),
                                  _boxTable(
                                    '${s(_d['homeName'])}技术统计',
                                    _maps(_d['homeBox']),
                                  ),
                                  for (final lu in l(_d['lineups'])) ...[
                                    sectionTitle(
                                      '${s(m(lu)['team'])} 阵容 ${s(m(lu)['formation'])}',
                                    ),
                                    ..._maps(m(lu)['players']).map(
                                      (x) => PrismCard(
                                        child: PrismListTile(
                                          onTap: () => _openPlayer(
                                            x['name'] ?? '',
                                            x['playerId'] ?? '',
                                            x['logo'] ?? '',
                                          ),
                                          leading: ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(20),
                                            child: netImg(x['logo'] ?? '',
                                                w: 40, h: 40),
                                          ),
                                          title: Text(
                                            '${x['number'] ?? ''} ${x['name'] ?? ''}',
                                          ),
                                          subtitle: Text(
                                            [
                                              x['starter'] ?? '',
                                              x['position'] ?? '',
                                              x['stats'] ?? '',
                                            ]
                                                .where((e) => e.isNotEmpty)
                                                .join(' · '),
                                          ),
                                          trailing: Text(
                                            x['score'] ?? '',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              color: Color(kRed),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (_maps(_d['teamStats']).isEmpty &&
                                      _maps(_d['homeBox']).isEmpty &&
                                      l(_d['lineups']).isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(24),
                                      child: Center(child: Text('暂无统计数据')),
                                    ),
                                ] else if (_tab == 3) ...[
                                  sectionTitle('相关讨论'),
                                  if (_discuss.isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(24),
                                      child: Center(child: Text('暂无讨论')),
                                    )
                                  else
                                    ..._discuss.map((post) => PostCard(post)),
                                ] else ...[
                                  // 直播：有文字直播事件就展示真实事件，无数据如实空状态
                                  if (_maps(_d['events']).isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(32),
                                      child: Center(
                                        child: Text(
                                          '暂无直播数据',
                                          style: TextStyle(
                                              color: Color(0xFF8A9099)),
                                        ),
                                      ),
                                    )
                                  else ...[
                                    sectionTitle(match.live ? '文字直播' : '比赛事件'),
                                    ..._maps(_d['events'])
                                        .reversed
                                        .take(200)
                                        .map(
                                          (e) => PrismCard(
                                            child: PrismListTile(
                                              dense: true,
                                              leading: officialBadge(
                                                  e['quarter'] ?? ''),
                                              title: Text(e['event'] ?? ''),
                                              trailing: Text(
                                                e['score'] ?? '',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                  ],
                                ],
                              ],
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

/// 评分条目：五星打分 + 评论 + 点亮
class ScoreItemPage extends StatefulWidget {
  final Map<String, String> item;
  final String league;
  final bool isBasketball;
  const ScoreItemPage(
    this.item, {
    super.key,
    this.league = 'NBA',
    this.isBasketball = false,
  });
  @override
  State<ScoreItemPage> createState() => _ScoreItemPageState();
}

class _ScoreItemPageState extends State<ScoreItemPage> {
  Map<String, String> _detail = {};
  List<Map<String, String>> _comments = [];
  bool _loading = true;
  bool _busy = false;
  int _myScore = 0;
  final _ctrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _detail = widget.item;
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        HupuApi.scoreItemDetail(
          widget.item['bizType'] ?? '',
          widget.item['bizNo'] ?? '',
        ),
        HupuApi.scoreComments(
          widget.item['bizType'] ?? '',
          widget.item['bizNo'] ?? '',
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _detail = {...widget.item, ...(results[0] as Map<String, String>)};
        _comments = results[1] as List<Map<String, String>>;
        _myScore = i(_detail['myScore']);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _rate(int star) async {
    if (_busy) return;
    setState(() => _busy = true);
    final score = star * 2;
    final err = _myScore == score
        ? await HupuApi.deleteScore(
            widget.item['bizType'] ?? '',
            widget.item['bizNo'] ?? '',
          )
        : await HupuApi.saveScore(
            widget.item['bizType'] ?? '',
            widget.item['bizNo'] ?? '',
            score,
          );
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      _toast(err);
    } else {
      setState(() => _myScore = _myScore == score ? 0 : score);
      _toast(_myScore == 0 ? '已取消评分' : '评分成功');
      _load();
    }
  }

  Future<void> _publish() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    final err = await HupuApi.publishScoreComment(
      widget.item['bizType'] ?? '',
      widget.item['bizNo'] ?? '',
      text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      _toast(err);
    } else {
      _ctrl.clear();
      _toast('评论成功');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(context, d['name'] ?? '评分'),
        body: Column(
          children: [
            Expanded(
              child: PrismRefresh(
                onRefresh: _load,
                color: const Color(kRed),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    Builder(
                      builder: (context) {
                        final dark =
                            Theme.of(context).brightness == Brightness.dark;
                        final avg = double.tryParse(d['score'] ?? '') ?? 0;
                        return Container(
                          margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: dark
                                  ? const [Color(0xFF2A2226), Color(0xFF050505)]
                                  : const [Color(0xFFFFF1F2), Colors.white],
                            ),
                            border: Border.all(
                              color: dark
                                  ? const Color(0xFF3A3236)
                                  : const Color(0xFFF6DDE0),
                              width: 0.7,
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: const Color(kRed)
                                              .withValues(alpha: .35),
                                          width: 1.5),
                                    ),
                                    child: ClipOval(
                                      child:
                                          netImg(d['logo'] ?? '', w: 62, h: 62),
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
                                                d['name'] ?? '',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                    fontSize: 19,
                                                    fontWeight:
                                                        FontWeight.w800),
                                              ),
                                            ),
                                            if ((d['label'] ?? '')
                                                .isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              officialBadge(d['label']!),
                                            ],
                                          ],
                                        ),
                                        if ((d['stats'] ?? '').isNotEmpty)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 4),
                                            child: Text(
                                              d['stats']!,
                                              style: const TextStyle(
                                                  fontSize: 12.5,
                                                  height: 1.4,
                                                  color: Color(0xFF868D96)),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        d['score'] ?? '-',
                                        style: const TextStyle(
                                          fontSize: 34,
                                          height: 1.05,
                                          fontWeight: FontWeight.w900,
                                          color: Color(kRed),
                                        ),
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          for (var star = 1; star <= 5; star++)
                                            Icon(
                                              avg >= star * 2 - 1
                                                  ? Icons.star
                                                  : Icons.star_border,
                                              size: 12,
                                              color: const Color(kRed),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${d['scoreCount'] ?? ''}人评分 · ${d['commentCount'] ?? ''}评论',
                                      style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF868D96)),
                                    ),
                                  ),
                                  if (widget.isBasketball &&
                                      (d['itemId'] ?? '').isNotEmpty)
                                    PrismTextButton(
                                      style: PrismTextButton.styleFrom(
                                        foregroundColor: const Color(kRed),
                                        padding: EdgeInsets.zero,
                                        minimumSize: const Size(0, 28),
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => PlayerPage(
                                            d['itemId']!,
                                            name: d['name'] ?? '',
                                            league: widget.league,
                                            logo: d['logo'] ?? '',
                                          ),
                                        ),
                                      ),
                                      child: const Text('球员详情 ›'),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: dark
                                      ? const Color(0xFF26262A)
                                      : const Color(0xFFF7F7F9),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    const SizedBox(width: 14),
                                    Text(
                                      _myScore > 0
                                          ? '我的评分 $_myScore 分'
                                          : '点星打分',
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600),
                                    ),
                                    const Spacer(),
                                    for (var star = 1; star <= 5; star++)
                                      PrismIconButton(
                                        visualDensity: VisualDensity.compact,
                                        iconSize: 28,
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                            minWidth: 36, minHeight: 36),
                                        icon: Icon(
                                          _myScore >= star * 2
                                              ? Icons.star
                                              : Icons.star_border,
                                          color: const Color(kRed),
                                        ),
                                        onPressed:
                                            _busy ? null : () => _rate(star),
                                      ),
                                    const SizedBox(width: 6),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    sectionTitle('评论'),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: PrismProgress()),
                      )
                    else if (_comments.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('暂无评论')),
                      )
                    else
                      ..._comments.map(
                        // 头像与昵称顶部对齐：旧版 PrismListTile leading 在高卡片
                        // 里垂直居中，头像跑到左下角。改 Row(start)。
                        (c) => PrismCard(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GestureDetector(
                                  onTap: (c['uid'] ?? '').isEmpty
                                      ? null
                                      : () => Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => UserPage(
                                                c['uid']!,
                                                name: c['user'] ?? '',
                                                avatar: c['avatar'] ?? '',
                                              ),
                                            ),
                                          ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(18),
                                    child: netImg(c['avatar'] ?? '',
                                        w: 40, h: 40),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              c['user'] ?? '',
                                              softWrap: true,
                                              style: const TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight:
                                                      FontWeight.w600),
                                            ),
                                          ),
                                          if (i(c['score']) > 0) ...[
                                            const SizedBox(width: 6),
                                            Text(
                                              '${c['score']}分',
                                              style: const TextStyle(
                                                color: Color(kRed),
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(c['content'] ?? ''),
                                      if ((c['images'] ?? '').isNotEmpty)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(top: 6),
                                          child: Wrap(
                                            spacing: 12,
                                            runSpacing: 12,
                                            children: [
                                              for (final u
                                                  in (c['images'] ?? '')
                                                      .split('|')
                                                      .where(
                                                          (x) => x.isNotEmpty))
                                                GestureDetector(
                                                  onTap: () => Navigator.push(
                                                    context,
                                                    MaterialPageRoute(
                                                      builder: (_) =>
                                                          ImagePage(u),
                                                    ),
                                                  ),
                                                  child: ClipRRect(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            12),
                                                    child: netImg(u,
                                                        w: 120, h: 120),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      Row(
                                        children: [
                                          Text(
                                            c['date'] ?? '',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFF868D96),
                                            ),
                                          ),
                                          const Spacer(),
                                          PrismTextButton.icon(
                                            icon: Icon(
                                              c['hasLight'] == '1'
                                                  ? Icons.thumb_up
                                                  : Icons.thumb_up_outlined,
                                              size: 16,
                                              color: c['hasLight'] == '1'
                                                  ? const Color(kRed)
                                                  : const Color(0xFF868D96),
                                            ),
                                            label: Text(
                                              c['lights'] ?? '0',
                                              style: TextStyle(
                                                color: c['hasLight'] == '1'
                                                    ? const Color(kRed)
                                                    : const Color(0xFF868D96),
                                              ),
                                            ),
                                            onPressed: () async {
                                              final on = c['hasLight'] != '1';
                                              final err = await HupuApi
                                                  .lightScoreComment(
                                                c['subjectId'] ?? '',
                                                c['commentId'] ?? '',
                                                on,
                                              );
                                              if (err != null) {
                                                _toast(err);
                                              } else if (mounted) {
                                                setState(() {
                                                  c['hasLight'] =
                                                      on ? '1' : '';
                                                  c['lights'] =
                                                      '${i(c['lights']) + (on ? 1 : -1)}';
                                                });
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    12, 6, 12, 10 + MediaQuery.of(context).viewInsets.bottom),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        decoration: InputDecoration(
                          hintText: '写评论',
                          filled: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onSubmitted: (_) => _publish(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    PrismFilledButton(
                      style: PrismFilledButton.styleFrom(
                        backgroundColor: const Color(kRed),
                      ),
                      onPressed: _busy ? null : _publish,
                      child: const Text('发送'),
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

/// 球员详情（官方 App 标准）：头部资料 + 数据/投篮/生涯/比赛/动态/资料
class PlayerPage extends StatefulWidget {
  final String playerId;
  final String name;
  final String league;
  final String logo;
  const PlayerPage(
    this.playerId, {
    super.key,
    this.name = '',
    this.league = 'NBA',
    this.logo = '',
  });
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  static const _tabs = ['数据', '投篮', '生涯', '比赛', '动态', '资料'];
  Map<String, dynamic> _d = {};
  bool _loading = true;
  Object? _error;
  String _season = '';
  int _tab = 0;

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
      final d = await HupuApi.playerDetail(
        widget.playerId,
        widget.league,
        season: _season,
      );
      if (!mounted) return;
      setState(() {
        _d = d;
        if (_season.isEmpty) _season = s(d['season']);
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

  List<Map<String, String>> _maps(String key) =>
      l(_d[key]).map((e) => m(e).map((k, v) => MapEntry(k, s(v)))).toList();

  Widget _empty(String text) => PrismCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 36),
          child: Center(
            child: Text(
              text,
              style: const TextStyle(color: Color(0xFF8A8F98), fontSize: 13.5),
            ),
          ),
        ),
      );

  // 官方赛季胶囊选择器（红字红描边）
  Widget _seasonPicker(List<String> seasons) {
    if (seasons.isEmpty) return const SizedBox.shrink();
    final cur = seasons.contains(_season) ? _season : seasons.first;
    return PopupMenuButton<String>(
      initialValue: cur,
      onSelected: (v) {
        if (v == _season) return;
        setState(() => _season = v);
        _load();
      },
      itemBuilder: (_) => [
        for (final x in seasons)
          PopupMenuItem(
            value: x,
            child: Row(
              children: [
                if (x == cur)
                  const Icon(Icons.check, size: 16, color: Color(kRed))
                else
                  const SizedBox(width: 16),
                const SizedBox(width: 6),
                Text('$x 赛季'),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(kRed).withValues(alpha: .07),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: const Color(kRed).withValues(alpha: .35),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$cur 赛季',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(kRed),
              ),
            ),
            const SizedBox(width: 3),
            const Icon(
              Icons.keyboard_arrow_down,
              size: 16,
              color: Color(kRed),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final name = s(_d['name']).isEmpty ? widget.name : s(_d['name']);
    final dark = Theme.of(context).brightness == Brightness.dark;
    const grey = Color(0xFF868D96);
    return Container(
      color: dark ? const Color(0xFF050505) : Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: netImg(
              s(_d['photo']).isEmpty ? widget.logo : s(_d['photo']),
              w: 92,
              h: 114,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (s(_d['number']).isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        '#${s(_d['number'])}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(kRed),
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(kRed).withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        widget.league.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(kRed),
                        ),
                      ),
                    ),
                  ],
                ),
                if (s(_d['engName']).isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    s(_d['engName']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: grey),
                  ),
                ],
                const SizedBox(height: 7),
                Text(
                  [
                    s(_d['team']),
                    s(_d['position']),
                    if (s(_d['age']).isNotEmpty) '${s(_d['age'])}岁',
                  ].where((e) => e.isNotEmpty).join(' · '),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (s(_d['height']).isNotEmpty) '身高 ${s(_d['height'])}',
                    if (s(_d['weight']).isNotEmpty) '体重 ${s(_d['weight'])}',
                    if (s(_d['wingspan']).isNotEmpty) '臂展 ${s(_d['wingspan'])}',
                    if (s(_d['salary']).isNotEmpty) '年薪 ${s(_d['salary'])}',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: grey),
                ),
                if (s(_d['alias']).isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '别名 ${s(_d['alias'])}',
                    style: const TextStyle(fontSize: 12, color: grey),
                  ),
                ],
                if (s(_d['tagName']).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: dark
                          ? const Color(0xFF1E1E22)
                          : const Color(0xFFF0F1F3),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      s(_d['tagThreadCount']).isEmpty ||
                              s(_d['tagThreadCount']) == '0'
                          ? s(_d['tagName'])
                          : '${s(_d['tagName'])} · ${s(_d['tagThreadCount'])} 帖',
                      style: const TextStyle(fontSize: 11.5, color: grey),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (s(_d['teamLogo']).isNotEmpty)
            GestureDetector(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TeamPage(
                    s(_d['team']),
                    logo: s(_d['teamLogo']),
                    league: widget.league,
                  ),
                ),
              ),
              child: netImg(
                s(_d['teamLogo']),
                w: 44,
                h: 44,
                fit: BoxFit.contain,
              ),
            ),
        ],
      ),
    );
  }

  // 官方指标格：小灰名 + 大数值 + 联盟排名
  Widget _metricGrid(List<Map<String, String>> items) {
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth > 720 ? 5 : (c.maxWidth > 520 ? 4 : 3);
        final w = (c.maxWidth - 24 - (cols - 1) * 8) / cols;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final x in items)
                Container(
                  width: w,
                  padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF050505)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF1E1E22)
                          : const Color(0xFFEDEEF0),
                      width: 0.5,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        x['name'] ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF8A8F98),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Flexible(
                            child: Text(
                              x['value'] ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if ((x['rank'] ?? '').isNotEmpty) ...[
                            const SizedBox(width: 5),
                            Text(
                              x['rank']!,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Color(kRed),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _dataTab(List<String> seasons) {
    final metrics = _maps('metrics');
    final groups = <String, List<Map<String, String>>>{};
    for (final x in metrics) {
      groups
          .putIfAbsent(
            (x['group'] ?? '').isEmpty ? '基础数据' : x['group']!,
            () => [],
          )
          .add(x);
    }
    // 核心数据条：得分/篮板/助攻/抢断/盖帽优先
    final core = <Map<String, String>>[];
    for (final key in ['得分', '篮板', '助攻', '抢断', '盖帽']) {
      for (final x in metrics) {
        if ((x['name'] ?? '').contains(key) && !core.contains(x)) {
          core.add(x);
          break;
        }
      }
    }
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
        child: Row(children: [_seasonPicker(seasons)]),
      ),
      if (metrics.isEmpty)
        _empty('该赛季暂无数据')
      else ...[
        if (core.length >= 3) ...[
          sectionTitle('核心数据'),
          PrismCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  for (var n = 0; n < core.length; n++) ...[
                    if (n > 0)
                      Container(
                        width: 0.5,
                        height: 36,
                        color: const Color(0xFFE9EAED),
                      ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            core[n]['value'] ?? '',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Color(kRed),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            core[n]['name'] ?? '',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF8A8F98),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        for (final entry in groups.entries) ...[
          sectionTitle(entry.key),
          _metricGrid(entry.value),
        ],
      ],
    ];
  }

  List<Widget> _shotTab(List<String> seasons) {
    final zones = _maps('zones');
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
        child: Row(children: [_seasonPicker(seasons)]),
      ),
      if (zones.isEmpty)
        _empty('该赛季暂无投篮数据')
      else ...[
        sectionTitle('投篮分布'),
        PrismCard(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                HotMap(zones),
                const SizedBox(height: 10),
                const Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 14,
                  children: [
                    _LegendDot(Color(0xFFFF781F), '高于平均'),
                    _LegendDot(Color(0xFFFFD600), '平均'),
                    _LegendDot(Color(0xFF45B5F5), '低于平均'),
                    Text(
                      '颜色越深命中率越高',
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
        sectionTitle('分区命中率'),
        dataTable(
          const ['区域', '命中/出手', '命中率', '水平'],
          [
            for (final z in zones)
              [
                '区域 ${z['area']}',
                '${z['fgm']}/${z['fgs']}',
                z['fgp'] ?? '',
                z['level'] == '1'
                    ? '高于平均'
                    : z['level'] == '3'
                        ? '低于平均'
                        : '平均',
              ],
          ],
          firstWidth: 82,
        ),
      ],
    ];
  }

  List<Widget> _careerTab() {
    final awards = _maps('awards');
    final career = m(_d['career']);
    final rows = l(career['rows']).map((r) => l(r).map(s).toList()).toList();
    return [
      if (awards.isNotEmpty) ...[
        sectionTitle('荣誉'),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth > 640 ? 3 : 2;
            final w = (c.maxWidth - 24 - (cols - 1) * 8) / cols;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final a in awards)
                    Container(
                      width: w,
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF050505)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF1E1E22)
                              : const Color(0xFFEDEEF0),
                          width: 0.5,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.emoji_events,
                                size: 15,
                                color: Colors.orange,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  a['name'] ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if ((a['count'] ?? '').isNotEmpty &&
                                  a['count'] != '1')
                                Text(
                                  '×${a['count']}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(kRed),
                                  ),
                                ),
                            ],
                          ),
                          if ((a['years'] ?? '').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              a['years']!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF8A8F98),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
      sectionTitle('历年赛季'),
      if (rows.isEmpty)
        _empty('暂无生涯数据')
      else
        dataTable(
          l(career['headers']).map(s).toList(),
          rows,
          firstWidth: 82,
          onRowTap: (r) {
            final raw = rows[r].isEmpty ? '' : rows[r].first;
            final parts = raw.split('-');
            var season = raw;
            if (parts.length == 2 && parts[0].length == 2) {
              season = '20${parts[0]}-20${parts[1]}';
            }
            final seasons = l(_d['seasons']).map(s).toList();
            if (season.contains('-') && seasons.contains(season)) {
              setState(() {
                _season = season;
                _tab = 0;
              });
              _load();
            }
          },
        ),
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(
          '点任意赛季查看该季数据',
          style: TextStyle(fontSize: 11.5, color: Color(0xFF8A8F98)),
        ),
      ),
    ];
  }

  List<Widget> _gamesTab(List<String> seasons) {
    final gameLog = m(_d['gameLog']);
    final rows = l(gameLog['rows']).map((r) => l(r).map(s).toList()).toList();
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
        child: Row(
          children: [
            _seasonPicker(seasons),
            const Spacer(),
            const Text(
              '点对手查看球队',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF8A8F98)),
            ),
          ],
        ),
      ),
      sectionTitle('逐场比赛'),
      if (rows.isEmpty)
        _empty('该赛季暂无比赛记录')
      else
        dataTable(
          l(gameLog['headers']).map(s).toList(),
          rows,
          firstWidth: 82,
          onRowTap: (r) {
            final opponent = rows[r].length > 2 ? rows[r][2] : '';
            if (opponent.isNotEmpty && opponent != '-') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TeamPage(opponent, league: widget.league),
                ),
              );
            }
          },
        ),
    ];
  }

  List<Widget> _newsTab() {
    final news = _maps('news');
    if (news.isEmpty) return [const SizedBox(height: 12), _empty('暂无动态')];
    return [
      const SizedBox(height: 8),
      for (final n in news)
        PrismCard(
          child: PrismInkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PostPage(Post(n['tid']!, n['title']!)),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          n['title']!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Row(
                          children: [
                            if ((n['time'] ?? '').isNotEmpty)
                              Text(
                                n['time']!,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF8A8F98),
                                ),
                              ),
                            const SizedBox(width: 12),
                            const Icon(
                              Icons.chat_bubble_outline,
                              size: 13,
                              color: Color(0xFF8A8F98),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              n['replies'] ?? '0',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF8A8F98),
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Icon(
                              Icons.thumb_up_outlined,
                              size: 13,
                              color: Color(0xFF8A8F98),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              n['lights'] ?? '0',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF8A8F98),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if ((n['img'] ?? '').isNotEmpty) ...[
                    const SizedBox(width: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: netImg(n['img']!, w: 108, h: 81),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
    ];
  }

  List<Widget> _infoTab() {
    final infos = <(String, String)>[
      ('出生日期', s(_d['birth'])),
      ('国籍/地区', s(_d['country'])),
      ('籍贯', s(_d['native'])),
      ('大学', s(_d['college'])),
      ('高中', s(_d['highSchool'])),
      ('选秀', s(_d['draft'])),
      ('身高', s(_d['height'])),
      ('体重', s(_d['weight'])),
      ('臂展', s(_d['wingspan'])),
      ('站立摸高', s(_d['reach'])),
      ('年薪', s(_d['salary'])),
      ('合同', s(_d['contract'])),
    ].where((e) => e.$2.isNotEmpty).toList();
    final history = _maps('teamHistory');
    final injuries = _maps('injuries');
    final dark = Theme.of(context).brightness == Brightness.dark;
    return [
      sectionTitle('个人资料'),
      if (infos.isEmpty)
        _empty('暂无资料')
      else
        PrismCard(
          child: Column(
            children: [
              for (var n = 0; n < infos.length; n++)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: n.isOdd
                        ? (dark
                            ? const Color(0xFF232325)
                            : const Color(0xFFFAFAFB))
                        : Colors.transparent,
                    borderRadius: BorderRadius.vertical(
                      top: n == 0 ? const Radius.circular(8) : Radius.zero,
                      bottom: n == infos.length - 1
                          ? const Radius.circular(8)
                          : Radius.zero,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 84,
                        child: Text(
                          infos[n].$1,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF8A8F98),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          infos[n].$2,
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      if (s(_d['bio']).isNotEmpty) ...[
        sectionTitle('简介'),
        PrismCard(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              s(_d['bio']),
              style: const TextStyle(fontSize: 13.5, height: 1.65),
            ),
          ),
        ),
      ],
      if (history.isNotEmpty) ...[
        sectionTitle('效力球队'),
        PrismCard(
          child: Column(
            children: [
              for (var n = 0; n < history.length; n++) ...[
                if (n > 0)
                  const PrismDivider(height: 0.5, indent: 14, endIndent: 14),
                PrismInkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TeamPage(
                        history[n]['name']!,
                        logo: history[n]['logo'] ?? '',
                        league: (history[n]['league'] ?? '').isEmpty
                            ? widget.league
                            : history[n]['league']!,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        if ((history[n]['logo'] ?? '').isNotEmpty) ...[
                          netImg(
                            history[n]['logo']!,
                            w: 26,
                            h: 26,
                            fit: BoxFit.contain,
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Text(
                            history[n]['name']!,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          history[n]['league'] ?? '',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF8A8F98),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.chevron_right,
                          size: 17,
                          color: Color(0xFFC3C7CE),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
      if (injuries.isNotEmpty) ...[
        sectionTitle('伤病记录'),
        PrismCard(
          child: Column(
            children: [
              for (var n = 0; n < injuries.length; n++) ...[
                if (n > 0)
                  const PrismDivider(height: 0.5, indent: 14, endIndent: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 96,
                        child: Text(
                          injuries[n]['date'] ?? '',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF8A8F98),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              [
                                injuries[n]['part'] ?? '',
                                injuries[n]['detail'] ?? '',
                              ].where((e) => e.isNotEmpty).join(' · '),
                              style: const TextStyle(
                                fontSize: 13.5,
                                height: 1.45,
                              ),
                            ),
                            if ((injuries[n]['status'] ?? '').isNotEmpty)
                              Text(
                                injuries[n]['status']!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(kRed),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final seasons = l(_d['seasons']).map(s).toList();
    final content = switch (_tab) {
      1 => _shotTab(seasons),
      2 => _careerTab(),
      3 => _gamesTab(seasons),
      4 => _newsTab(),
      5 => _infoTab(),
      _ => _dataTab(seasons),
    };
    return SwipeBack(
      child: PrismScaffold(
        appBar: topBar(
          context,
          s(_d['name']).isEmpty ? widget.name : s(_d['name']),
        ),
        body: _loading
            ? skeletonList()
            : _error != null
                ? errorRetry(_error!, _load)
                : Column(
                    children: [
                      _header(),
                      officialTabs(
                        labels: _tabs,
                        selected: _tab,
                        expand: true,
                        onTap: (n) => setState(() => _tab = n),
                      ),
                      Expanded(
                        child: TabSwipe(
                          onPrev:
                              _tab > 0 ? () => setState(() => _tab--) : null,
                          onNext: _tab < _tabs.length - 1
                              ? () => setState(() => _tab++)
                              : null,
                          child: PrismRefresh(
                            onRefresh: _load,
                            color: const Color(kRed),
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.only(bottom: 112),
                              children: content,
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

// ---------- 用户个人中心 / 球队 / 大图 ----------
