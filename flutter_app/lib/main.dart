import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import 'api.dart';
import 'prism_shell.dart';
import 'extra_api.dart';
import 'update.dart';

part 'pages/widgets.dart';
part 'pages/shell.dart';
part 'pages/home.dart';
part 'pages/discover_score.dart';
part 'pages/match.dart';
part 'pages/user_team.dart';
part 'pages/post_profile.dart';
part 'pages/misc.dart';

// ---------- 本地存储（窗口记忆/设置/收藏分组/签名/隐私/版本号） ----------
class Store {
  // 安卓必须存应用私有 filesDir（升级保留）；旧版落 systemTemp 缓存目录，
  // 升级/清缓存即丢登录。main 启动时经原生通道注入持久目录并迁移旧数据。
  static String? _baseDir;
  static File get _f {
    final base = _baseDir ??
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory('$base/.hupuhub');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}/store.json');
  }

  static Future<void> init() async {
    if (Platform.isAndroid) {
      try {
        final dir = await nativeChannel.invokeMethod<String>('appDir');
        if (dir != null && dir.isNotEmpty) {
          final legacy =
              File('${Directory.systemTemp.path}/.hupuhub/store.json');
          _baseDir = dir;
          if (!_f.existsSync() && legacy.existsSync()) {
            try {
              legacy.copySync(_f.path);
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    load();
  }

  static Map<String, dynamic> data = {};
  static void load() {
    try {
      if (_f.existsSync()) data = m(jsonDecode(_f.readAsStringSync()));
    } catch (_) {}
    // 版本号每启动后延（构建计数）
    data['build'] = i(data['build']) + 1;
    save();
  }

  static void save() {
    try {
      _f.writeAsStringSync(jsonEncode(data));
    } catch (_) {}
  }

  static String get version => kAppVersion;
}

final navigatorKey = GlobalKey<NavigatorState>();
final themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);
bool? _windowDark;

/// Mac 窗口标题栏随 App 主题：深色变黑、浅色变白（原生侧 setWindowDark）。
void syncWindowDark(bool dark) {
  if (_windowDark == dark) return;
  _windowDark = dark;
  nativeChannel.invokeMethod('setWindowDark', dark).catchError((_) => null);
}
final fontScale = ValueNotifier<double>(1.0);
final titleBold = ValueNotifier<bool>(true); // 帖子标题加粗开关
final hideUnreadBadge = ValueNotifier<bool>(false); // 屏蔽未读红点与数字

/// 动效测试（v1.0.82 仅用户测试）：统一贝塞尔缓动 cubic-bezier(0.22,1,0.36,1)
const kMotionCurve = Cubic(0.22, 1, 0.36, 1);
const kBounceCurve = Cubic(0.34, 1.4, 0.64, 1); // 轻微 overshoot 回弹

/// NumberFlow 式数字滚动：值变化时新数字自下滚入，流畅优先、零依赖。
class RollingNumber extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const RollingNumber(this.text, {super.key, this.style});
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        switchInCurve: kMotionCurve,
        switchOutCurve: kMotionCurve,
        transitionBuilder: (child, anim) => ClipRect(
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.6), end: Offset.zero)
                .animate(anim),
            child: FadeTransition(opacity: anim, child: child),
          ),
        ),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.center,
          children: [...previous, if (current != null) current],
        ),
        child: Text(text,
            key: ValueKey(text),
            style: (style ?? const TextStyle())
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
      );
}

/// Animate UI 式开关回弹：切换时开关轻微缩放回弹。
class BounceSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const BounceSwitch({super.key, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.92, end: 1.0),
        duration: const Duration(milliseconds: 320),
        curve: kBounceCurve,
        key: ValueKey(value),
        builder: (_, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: PrismSwitch(value: value, onChanged: onChanged),
      );
}
final unread = ValueNotifier<int>(0);
final accountProfile = ValueNotifier<Map<String, String>>({});
final bottomStyle = ValueNotifier<String>('frosted');
final bottomBarAlways = ValueNotifier<bool>(false); // true 常驻 / false 自动隐藏
final displayMode = ValueNotifier<String>('auto'); // auto/landscape/portrait
final tabSwipeProgress = ValueNotifier<double>(0);
final bottomBarVisible = ValueNotifier<bool>(
    true); // 上滑隐藏底栏，下滑/停下恢复 // 左右滑切频道进度（下划线同步） // frosted 磨砂 / liquid 液态

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = AppHttpOverrides();
  await Store.init();
  bottomStyle.value = s(Store.data['bottomStyle']).isEmpty
      ? 'frosted'
      : s(Store.data['bottomStyle']);
  bottomBarAlways.value = Store.data['bottomBarAlways'] == true;
  // 主题/字号重启不保存根源：旧版设置只改 notifier、启动从不读取。现持久化恢复。
  themeMode.value = switch (s(Store.data['themeMode'])) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
  final fs = Store.data['fontScale'];
  if (fs is num && fs >= 0.8 && fs <= 1.3) fontScale.value = fs.toDouble();
  titleBold.value = Store.data['titleBold'] != false;
  hideUnreadBadge.value = Store.data['hideUnreadBadge'] == true;
  if (bottomBarAlways.value) bottomBarVisible.value = true;
  displayMode.value = s(Store.data['displayMode']).isEmpty
      ? 'auto'
      : s(Store.data['displayMode']);
  HupuApi.cookie = s(Store.data['cookie']);
  // Set-Cookie 刷新（登录/风控 Cookie）后持久化，升级不丢登录态
  HupuApi.onCookieChanged = (c) {
    Store.data['cookie'] = c;
    Store.save();
  };
  // v1.0.73 用户要求取消拦截：一次性迁移把旧默认 false 重置为 true，
  // 之后尊重用户在设置里的选择。
  if (Store.data['allowWebWriteMigrated73'] != true) {
    Store.data['allowWebWrite'] = true;
    Store.data['allowWebWriteMigrated73'] = true;
    Store.save();
  }
  ExtraApi.webWriteEnabled = Store.data['allowWebWrite'] != false;
  ExtraApi.deviceId = s(Store.data['deviceId']);
  ExtraApi.onDeviceIdChanged = (id) {
    Store.data['deviceId'] = id;
    Store.save();
  };
  // 图片缓存上限 256MB
  PaintingBinding.instance.imageCache.maximumSizeBytes = 256 << 20;
  runApp(const HupuHubApp());
  initWindowMemory();
  startMatchNotify();
  // 启动静默检查更新（设置可关）：有新版才弹窗，失败不打扰
  if (Store.data['autoUpdateCheck'] != false) {
    Future<void>.delayed(const Duration(seconds: 4), () {
      final ctx = navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        checkForUpdate(ctx, manual: false);
      }
    });
  }
}


/// 深浅主题共用同一套尺寸（字号/内边距/按钮密度），只换颜色。
/// 根源：旧版两套 ThemeData 手写两遍，暗黑漏了 segmentedButtonTheme
/// 与 chip padding，设置页切换深浅时分段按钮/胶囊大小跳动对不齐。
ThemeData hupuTheme(bool dark) {
  final fg = dark ? const Color(0xFFF2F2F2) : const Color(0xFF191919);
  final sub = dark ? const Color(0xFF9A9AA0) : const Color(0xFF8A8F98);
  final surface = dark ? const Color(0xFF000000) : Colors.white;
  final fill = dark ? const Color(0xFF17171A) : const Color(0xFFF0F1F3);
  final line = dark ? const Color(0xFF1E1E22) : const Color(0xFFE9EAED);
  return ThemeData(
    // 安卓不写死 Roboto：默认主题指定 Roboto 会绕过系统 sans-serif
    // 别名，字体模块把 weight400 映射到 430 也生效不了。改走系统
    // sans-serif，字重跟随系统/字体模块（2026-12-31 用户实测）。
    fontFamily: Platform.isAndroid ? 'sans-serif' : null,
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: dark
        ? const ColorScheme.dark(
            primary: Color(kRed),
            onPrimary: Colors.white,
            surface: Color(0xFF000000),
            onSurface: Color(0xFFF2F2F2),
            onSurfaceVariant: Color(0xFF9A9AA0),
            outline: Color(0xFF26262B),
            surfaceContainerHighest: Color(0xFF17171A),
            primaryContainer: Color(0xFF17171A),
            onPrimaryContainer: Color(0xFF9A9AA0),
          )
        : const ColorScheme.light(
            primary: Color(kRed),
            onPrimary: Colors.white,
            surface: Colors.white,
            onSurface: Color(0xFF191919),
            onSurfaceVariant: Color(0xFF8A8F98),
            outline: Color(0xFFE9EAED),
            surfaceContainerHighest: Color(0xFFF0F1F3),
            primaryContainer: Color(0xFFF0F1F3),
            onPrimaryContainer: Color(0xFF8A8F98),
          ),
    scaffoldBackgroundColor: dark ? const Color(0xFF000000) : const Color(0xFFF4F5F7),
    dividerColor: line,
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: fg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 16,
      shape: Border(bottom: BorderSide(color: line, width: 0.5)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: fill,
      selectedColor: const Color(kRed),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: dark ? fg : const Color(0xFF33373D),
      ),
      secondaryLabelStyle: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
      checkmarkColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      titleTextStyle: TextStyle(fontSize: 15, color: fg, fontWeight: FontWeight.w500),
      subtitleTextStyle: TextStyle(fontSize: 12, color: sub),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        textStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        side: WidgetStateProperty.all(
          BorderSide(color: dark ? const Color(0xFF2E2E33) : const Color(0xFFE0E1E5)),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? const Color(kRed)
              : surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : (dark ? fg : const Color(0xFF33373D)),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: fill,
      hintStyle: TextStyle(color: dark ? const Color(0xFF8E8E96) : const Color(0xFF868D96), fontSize: 14),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Color(kRed), width: 1),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: dark ? const Color(0xFF0D0D0F) : Colors.white,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: dark ? const Color(0xFF2E2E33) : const Color(0xFFEDEEF0), width: 0.5),
      ),
    ),
  );
}

class HupuHubApp extends StatelessWidget {
  const HupuHubApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeMode,
      builder: (_, mode, __) => MaterialApp(
        title: 'HupuHub',
        debugShowCheckedModeBanner: false,
        themeMode: mode,
        theme: hupuTheme(false),
        darkTheme: hupuTheme(true),
        builder: (ctx, child) {
          syncWindowDark(mode == ThemeMode.dark ||
              (mode == ThemeMode.system &&
                  MediaQuery.platformBrightnessOf(ctx) == Brightness.dark));
          return ValueListenableBuilder<double>(
          valueListenable: fontScale,
          builder: (_, scale, __) => MediaQuery(
            data: MediaQuery.of(ctx)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: FpsLogger(child: PrismScope(dark: mode == ThemeMode.dark || (mode == ThemeMode.system && MediaQuery.platformBrightnessOf(ctx) == Brightness.dark), seed: const Color(kRed), child: ValueListenableBuilder<String>(
              valueListenable: displayMode,
              // 恒定包裹：跨 760 阈值时若增删 wideCenter，整棵树换位
              // 重建，RootPage/PageView 状态与滚动位置全丢（横竖切换错乱根源）。
              builder: (_, mode, __) =>
                  wideCenter(child!, maxWidth: mode == 'portrait' ? 760 : 1512),
            )),
            ),
          ),
          );
        },
        navigatorKey: navigatorKey,
        scrollBehavior: const MaterialScrollBehavior().copyWith(
          dragDevices: {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
            PointerDeviceKind.stylus,
          },
        ),
        home: const RootPage(),
      ),
    );
  }
}

// ---------- 宽屏（Mac/Windows）适配 ----------
// 安卓窄屏保持原样；宽屏内容居中限宽、多列卡片，避免手机单列被拉宽显简陋。
bool isWideCtx(BuildContext c) => MediaQuery.sizeOf(c).width >= 900;

/// 横屏（侧边栏）布局判定，与 RootPage 一致：强制横/竖优先，自动看 760 阈值
bool isWideLayout(BuildContext c) => displayMode.value == 'landscape'
    ? true
    : displayMode.value == 'portrait'
        ? false
        : MediaQuery.sizeOf(c).width >= 760;
int feedCols(double w) => w >= 1180 ? 3 : (w >= 820 ? 2 : 1);

Widget wideCenter(Widget child, {double maxWidth = 1280}) => LayoutBuilder(
      builder: (_, c) => Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: c.maxWidth > maxWidth ? maxWidth : c.maxWidth,
          height: c.maxHeight.isFinite ? c.maxHeight : null,
          child: child,
        ),
      ),
    );

/// 帖子流：窄屏单列，宽屏 2/3 列网格（同一批 PostCard，功能不缺）
Widget postFeed(
  List<Post> posts, {
  ScrollController? controller,
  Widget? footer,
  double bottomPad = 112,
}) =>
    LayoutBuilder(
      builder: (ctx, c) {
        final cols = feedCols(c.maxWidth);
        return CustomScrollView(
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            if (cols == 1)
              SliverList.builder(
                itemCount: posts.length,
                itemBuilder: (_, n) => PostCard(posts[n]),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisExtent: 132 * MediaQuery.textScalerOf(ctx).scale(1),
                    crossAxisSpacing: 2,
                    mainAxisSpacing: 2,
                  ),
                  itemCount: posts.length,
                  itemBuilder: (_, n) => PostCard(posts[n], fill: true),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(bottom: bottomPad),
                child: footer ?? const SizedBox.shrink(),
              ),
            ),
          ],
        );
      },
    );

// ---------- 通用组件 ----------
Widget skeletonList() => ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 6),
      itemCount: 8,
      itemBuilder: (_, __) => PrismCard(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 15,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: .22),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(height: 9),
                    Container(
                      height: 15,
                      width: 170,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: .16),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      height: 11,
                      width: 120,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Container(
                width: 108,
                height: 80,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ],
          ),
        ),
      ),
    );

Widget errorRetry(Object e, VoidCallback retry) => Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.wifi_off_outlined,
              size: 40, color: Color(0xFFB8BCC4)),
          const SizedBox(height: 10),
          const Text('加载失败，请检查网络', style: TextStyle(color: Color(0xFF8A8F98))),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: SelectableText('$e',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Color(0xFF8A8F98))),
          ),
          const SizedBox(height: 8),
          PrismFilledButton(onPressed: retry, child: const Text('重试')),
        ],
      ),
    );

/// 图片 Provider：字节经 httpFetchBytes 多通道回退加载，
/// 不用框架 NetworkImage 的单通道共享客户端（Windows 图片全灭根源）。
