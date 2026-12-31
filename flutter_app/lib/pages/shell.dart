part of '../main.dart';

class RootPage extends StatefulWidget {
  const RootPage({super.key});
  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage> {
  int _index = 0;
  Timer? _unreadTimer;
  Timer? _barTimer;
  final _pageCtrl = PageController();
  bool? _lastWide;

  void _go(int n) {
    if (n == _index) return;
    setState(() => _index = n);
    if (_pageCtrl.hasClients) {
      _pageCtrl.animateToPage(
        n,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _refreshUnread();
    _refreshProfile();
    _unreadTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _refreshUnread(),
    );
  }

  Future<void> _refreshProfile() async {
    if (!ExtraApi.loggedIn) return;
    try {
      final p = await ExtraApi.myProfile();
      if (p.isNotEmpty) accountProfile.value = p;
    } catch (_) {}
  }

  Future<void> _refreshUnread() async {
    final uid = ExtraApi.uid;
    final count = await ExtraApi.unreadCount();
    if (mounted && uid == ExtraApi.uid) unread.value = count;
  }

  @override
  void dispose() {
    _unreadTimer?.cancel();
    _barTimer?.cancel();
    _pageCtrl.dispose();
    super.dispose();
  }

  final _pages = const [
    HomePage(),
    DiscoverPage(),
    ScorePage(),
    ProfilePage(),
    SettingsPage(),
  ];
  static const _labels = ['首页', '发现', '评分', '我的', '设置'];
  static const _icons = [
    Icons.home_outlined,
    Icons.explore_outlined,
    Icons.star_outline,
    Icons.person_outline,
    Icons.settings_outlined,
  ];
  static const _iconsOn = [
    Icons.home,
    Icons.explore,
    Icons.star,
    Icons.person,
    Icons.settings,
  ];

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: displayMode,
        builder: (ctx, mode, __) => _build(ctx, mode),
      );

  Widget _build(BuildContext context, String mode) {
    final screenW = MediaQuery.of(context).size.width;
    // 自动：窗口宽度低于 760 自动竖屏（底栏），达到阈值横屏（侧边栏）
    final wide = isWideLayout(context);
    // 宽屏侧栏上下排列，页面须上下滑动；竖屏底栏左右排列，页面左右
    // 滑动。横竖切换改变 PageView 轴向后，下一帧把控制器校准回当前
    // 板块，避免旧轴向像素偏移换算到新轴向造成错位。
    if (_lastWide != null && _lastWide != wide) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageCtrl.hasClients) _pageCtrl.jumpToPage(_index);
      });
    }
    _lastWide = wide;
    final rail = wide && screenW < 760;
    final sidebarW = rail ? 76.0 : 212.0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final body = NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis != Axis.vertical) return false;
        if (bottomBarAlways.value) {
          bottomBarVisible.value = true;
          return false;
        }
        if (n is UserScrollNotification) {
          // 上滑（内容向末尾滚）隐藏，下滑恢复
          if (n.direction == ScrollDirection.reverse) {
            bottomBarVisible.value = false;
          } else if (n.direction == ScrollDirection.forward) {
            bottomBarVisible.value = true;
          }
        }
        // 滑动停下后底栏再次出现
        _barTimer?.cancel();
        _barTimer = Timer(const Duration(milliseconds: 800), () {
          bottomBarVisible.value = true;
        });
        return false;
      },
      child: PageView.builder(
        controller: _pageCtrl,
        scrollDirection: wide ? Axis.vertical : Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _pages.length,
        itemBuilder: (_, n) => _KeepAlive(child: _pages[n]),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          final nav = navigatorKey.currentState;
          if (nav != null && nav.canPop()) nav.pop();
        },
        for (var n = 0; n < 5; n++)
          SingleActivator(
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + n),
            meta: true,
          ): () => _go(n),
        for (var n = 0; n < 5; n++)
          SingleActivator(
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + n),
            control: true,
          ): () => _go(n),
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          // 底栏切换不记忆、不进返回栈：主页按返回直接退出 App，
          // 不再按点过底栏的顺序逐个回切（2026-12-31 用户反馈）。
          // 子页面是独立路由，返回仍回上一级，不受影响。
          canPop: true,
          child: PrismScaffold(
            // 结构恒定（Stack+Row+侧栏容器+Expanded 永远在位），横竖
            // 切换只改宽度/显隐。旧实现 wide 与窄屏是两棵不同结构的树，
            // 切换时 body 换位重建：PageView 回到第 0 页而 _index 不变、
            // 各列表滚动位置丢失，表现为位置错乱。底栏改 Stack 悬浮层，
            // 不再增删 bottomNavigationBar 改变 body 高度。
            body: Stack(
              children: [
                Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      width: wide ? sidebarW : 0,
                      color: dark ? const Color(0xFF050505) : Colors.white,
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.centerLeft,
                          minWidth: sidebarW,
                          maxWidth: sidebarW,
                          child: wide
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          16, 20, 16, 12),
                                      child: Row(
                                        children: [
                                          ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: Image.asset(
                                              'assets/icon.png',
                                              width: 36,
                                              height: 36,
                                            ),
                                          ),
                                          if (!rail) const SizedBox(width: 10),
                                          if (!rail)
                                            const Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'HupuHub',
                                                  style: TextStyle(
                                                    fontSize: 17,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                Text(
                                                  'Flutter 版',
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
                                    for (var n = 0; n < 5; n++) ...[
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 5,
                                        ),
                                        child: PrismListTile(
                                          minTileHeight: 52,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 12),
                                          hoverColor: const Color(kRed)
                                              .withValues(alpha: 0.07),
                                          leading: ValueListenableBuilder<int>(
                                            valueListenable: unread,
                                            builder: (_, v, __) => Badge(
                                              isLabelVisible: n == 3 && v > 0 && !hideUnreadBadge.value,
                                              label:
                                                  Text(v > 99 ? '99+' : '$v'),
                                              child: Container(
                                                width: 36,
                                                height: 36,
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(11),
                                                  // 图标无红色大方块底，选中只靠胶囊高亮+红图标
                                                  gradient: LinearGradient(
                                                          colors: dark
                                                              ? const [
                                                                  Color(
                                                                      0xFF2A2A30),
                                                                  Color(
                                                                      0xFF1B1B20),
                                                                ]
                                                              : const [
                                                                  Color(
                                                                      0xFFF4F5F7),
                                                                  Color(
                                                                      0xFFE8EAEE),
                                                                ]),
                                                  border: Border.all(
                                                    color: (dark
                                                            ? Colors.white
                                                                .withValues(
                                                                    alpha: 0.10)
                                                            : Colors.black
                                                                .withValues(
                                                                    alpha:
                                                                        0.06)),
                                                  ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black
                                                              .withValues(
                                                                  alpha: 0.06),
                                                      blurRadius: 6,
                                                      offset:
                                                          const Offset(0, 2),
                                                    ),
                                                  ],
                                                ),
                                                child: Icon(
                                                  _index == n
                                                      ? _iconsOn[n]
                                                      : _icons[n],
                                                  size: 21,
                                                  color: _index == n
                                                      ? const Color(kRed)
                                                      : (dark
                                                          ? const Color(
                                                              0xFFC9CDD4)
                                                          : const Color(
                                                              0xFF4A5058)),
                                                ),
                                              ),
                                            ),
                                          ),
                                          title: rail
                                              ? null
                                              : Text(_labels[n],
                                                  style: TextStyle(
                                                    fontSize: 14.5,
                                                    letterSpacing: 4,
                                                    fontWeight: _index == n
                                                        ? FontWeight.w800
                                                        : FontWeight.w600,
                                                    color: _index == n
                                                        ? const Color(kRed)
                                                        : null,
                                                  )),
                                          selected: _index == n,
                                          // 胶囊高亮：选中/悬停整行圆角胶囊
                                          selectedTileColor: const Color(kRed)
                                              .withValues(alpha: 0.12),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          onTap: () => _go(n),
                                        ),
                                      ),
                                      // 选项间优雅分割：两端渐隐的发丝线
                                      if (n < 4)
                                        Container(
                                          height: 1,
                                          margin: EdgeInsets.symmetric(
                                              horizontal: rail ? 20 : 24,
                                              vertical: 1),
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(colors: [
                                              Colors.transparent,
                                              (dark
                                                      ? Colors.white
                                                      : Colors.black)
                                                  .withValues(alpha: 0.14),
                                              Colors.transparent,
                                            ]),
                                          ),
                                        ),
                                    ],
                                    const Spacer(),
                                    _SidebarAccountCard(
                                      rail: rail,
                                      dark: dark,
                                      onTap: () => _go(3),
                                    ),
                                    if (!rail)
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            20, 10, 20, 0),
                                        child: Text(
                                          '⌘1–5 切换 · Esc 返回',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: dark
                                                ? const Color(0xFF8E8E96)
                                                : const Color(0xFF9AA0A8),
                                          ),
                                        ),
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          20, 2, 20, 14),
                                      child: Text(
                                        rail ? '' : 'v${Store.version}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF868D96),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ),
                    // 优雅分割线：0.5 细线 + 低对比色，不再大黑线
                    VerticalDivider(
                      width: wide ? 0.5 : 0,
                      thickness: 0.5,
                      color: dark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                    ),
                    Expanded(
                      child: wideCenter(body, maxWidth: wide ? 1280 : 760),
                    ),
                  ],
                ),
                if (!wide)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: ValueListenableBuilder<bool>(valueListenable: bottomBarVisible, builder: (_, vis, __) => AnimatedSlide(offset: vis ? Offset.zero : const Offset(0, 1.4), duration: const Duration(milliseconds: 280), curve: kMotionCurve, child: PrismBottomBar(index: _index, onSelect: _go))),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 侧边栏底部账号卡：发丝线分隔 + 头像描边环 + 昵称/等级胶囊，
/// 未登录右侧红色「登录」胶囊，未读数并入副行，点击进「我的」
class _SidebarAccountCard extends StatelessWidget {
  final bool rail;
  final bool dark;
  final VoidCallback onTap;
  const _SidebarAccountCard(
      {required this.rail, required this.dark, required this.onTap});
  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<Map<String, String>>(
        valueListenable: accountProfile,
        builder: (_, p, __) => ValueListenableBuilder<int>(
          valueListenable: unread,
          builder: (_, unreadCount, __) {
            final loggedIn = ExtraApi.loggedIn;
            final name = !loggedIn
                ? '未登录'
                : ((p['name'] ?? '').isEmpty ? '已登录' : p['name']!);
            final level = loggedIn ? (p['level'] ?? '') : '';
            final sub = !loggedIn
                ? '登录后同步关注与消息'
                : [
                    if ((p['fans'] ?? '').isNotEmpty) '粉丝 ${p['fans']}',
                    if (unreadCount > 0 && !hideUnreadBadge.value)
                      '未读 ${unreadCount > 99 ? '99+' : unreadCount}',
                  ].join(' · ');
            final avatar = Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(kRed).withValues(alpha: 0.35),
                  width: 1.2,
                ),
              ),
              child: PrismAvatar(
                radius: rail ? 17 : 19,
                backgroundColor:
                    dark ? const Color(0xFF26262B) : const Color(0xFFF0F1F3),
                backgroundImage: (p['avatar'] ?? '').isEmpty
                    ? null
                    : NetImageProvider(p['avatar']!),
                child: (p['avatar'] ?? '').isEmpty
                    ? Icon(Icons.person,
                        color: dark
                            ? const Color(0xFF8E8E96)
                            : const Color(0xFF9AA0A8),
                        size: 20)
                    : null,
              ),
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 0.5,
                  margin: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      Colors.transparent,
                      (dark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.10),
                      Colors.transparent,
                    ]),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: rail ? 8 : 10),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    child: PrismInkWell(
                      borderRadius: BorderRadius.circular(14),
                      hoverColor: const Color(kRed).withValues(alpha: 0.05),
                      onTap: onTap,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: rail ? 6 : 10, vertical: 10),
                        child: rail
                            ? Center(
                                child: Badge(
                                  isLabelVisible: unreadCount > 0 && !hideUnreadBadge.value,
                                  label: Text(unreadCount > 99
                                      ? '99+'
                                      : '$unreadCount'),
                                  child: avatar,
                                ),
                              )
                            : Row(
                                children: [
                                  Badge(
                                    isLabelVisible: unreadCount > 0 && !hideUnreadBadge.value,
                                    label: Text(unreadCount > 99
                                        ? '99+'
                                        : '$unreadCount'),
                                    child: avatar,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      height: 1.2)),
                                            ),
                                            if (level.isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 1.5),
                                                decoration: BoxDecoration(
                                                  color: const Color(kRed)
                                                      .withValues(alpha: 0.10),
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                ),
                                                child: Text(level,
                                                    style: const TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: Color(kRed),
                                                        height: 1.2)),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(sub.isEmpty ? '查看我的主页' : sub,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFF868D96),
                                                height: 1.2)),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  if (!loggedIn)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(kRed),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: const Text('登录',
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                              height: 1.2)),
                                    )
                                  else
                                    const Icon(Icons.chevron_right,
                                        size: 18, color: Color(0xFF9AA0A8)),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
}

/// 悬浮玻璃底栏：独立 StatefulWidget，滑动时只重建底栏本身，
/// 不重建 RootPage/PageView（旧实现每帧 setState 重建全部页面致卡顿）；
/// 单一 pan 手势接管（旧实现长按+横拖+子 PrismInkWell 点击三方竞技致触控失效），
/// 按下即跟随，滑到哪里松手就切到哪个界面，轻点同样生效。
