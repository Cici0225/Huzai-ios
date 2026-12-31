// MD Glass / prism_ui 标准化壳层（GPL-3.0，见仓库 LICENSE）。
// 玻璃只用于顶/底栏（风险规避：列表不用 BackdropFilter 保帧率）。
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show ButtonStyle, ShapeBorder, VisualDensity, IconThemeData, MaterialTapTargetSize;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:prism_ui/icons/icons.dart' as prism;

/// prism 主题 + 液态玻璃作用域注入。Material 页面仍在下方，
/// prism 组件（底栏等）从这里取 Theme/ColorScheme/玻璃质量。
class PrismScope extends StatelessWidget {
  final bool dark;
  final Color seed;
  final Widget child;
  const PrismScope(
      {super.key, required this.dark, required this.seed, required this.child});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return prism.Theme(
      data: prism.ThemeData(
        colorScheme: prism.ColorScheme.fromSeed(
          seedColor: seed,
          brightness: dark ? Brightness.dark : Brightness.light,
          style: prism.ColorStyle.vivid,
        ),
      ),
      child: prism.ViewScope(
        size: size,
        isMobile: size.width < 600,
        child: prism.LiquidGlassScope(
          enabled: true,
          quality: prism.LiquidGlassQuality.standard,
          child: prism.LiquidGlassHost(enabled: true, child: child),
        ),
      ),
    );
  }
}

/// 五项自绘 Glyph（24 网格描边，与 prism 图标引擎同规范）。
abstract final class HupuGlyphs {
  static const home = prism.Glyph([
    prism.GlyphPolyline([
      prism.GlyphVertex(4, 11),
      prism.GlyphVertex(12, 4, 1.5),
      prism.GlyphVertex(20, 11),
    ]),
    prism.GlyphPolyline([
      prism.GlyphVertex(6.5, 9.5),
      prism.GlyphVertex(6.5, 20, 1.5),
      prism.GlyphVertex(17.5, 20, 1.5),
      prism.GlyphVertex(17.5, 9.5),
    ]),
  ]);
  static const discover = prism.Glyph([
    prism.GlyphCircle(12, 12, 8.5),
    prism.GlyphPolyline([
      prism.GlyphVertex(15.5, 8.5),
      prism.GlyphVertex(13.2, 13.2),
      prism.GlyphVertex(8.5, 15.5),
      prism.GlyphVertex(10.8, 10.8),
    ], closed: true),
  ]);
  static const score = prism.Glyph([
    prism.GlyphPolyline([
      prism.GlyphVertex(12, 3.8, 1),
      prism.GlyphVertex(14.6, 9.2),
      prism.GlyphVertex(20.4, 9.8, 1),
      prism.GlyphVertex(16, 13.7),
      prism.GlyphVertex(17.4, 19.6, 1),
      prism.GlyphVertex(12, 16.4),
      prism.GlyphVertex(6.6, 19.6, 1),
      prism.GlyphVertex(8, 13.7),
      prism.GlyphVertex(3.6, 9.8, 1),
      prism.GlyphVertex(9.4, 9.2),
    ], closed: true),
  ]);
  static const person = prism.Glyph([
    prism.GlyphCircle(12, 8.2, 3.8),
    prism.GlyphArc(12, 20.5, 6.5, 3.55, 2.32),
  ]);
  static const settings = prism.Glyph([
    prism.GlyphCircle(12, 12, 3.2),
    prism.GlyphCircle(12, 12, 7.6),
  ]);
}

/// prism FloatingNavigationBar 五项底栏；滚动隐藏由外层 AnimatedSlide 控制。
class PrismBottomBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const PrismBottomBar({super.key, required this.index, required this.onSelect});

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: prism.FloatingNavigationBar(
            selectedIndex: index,
            onSelected: onSelect,
            destinations: const [
              prism.NavigationDestination(glyph: HupuGlyphs.home, label: '首页'),
              prism.NavigationDestination(
                  glyph: HupuGlyphs.discover, label: '发现'),
              prism.NavigationDestination(glyph: HupuGlyphs.score, label: '评分'),
              prism.NavigationDestination(glyph: HupuGlyphs.person, label: '我的'),
              prism.NavigationDestination(
                  glyph: HupuGlyphs.settings, label: '设置'),
            ],
          ),
        ),
      );
}

// ---- prism 适配层：页面组件全量替换 Material（无原生残留）----
// 帧率日志：真机滚动时每秒输出 fps，验收 110-120（iPhone Air）。
class FpsLogger extends StatefulWidget {
  final Widget child;
  const FpsLogger({super.key, required this.child});
  @override State<FpsLogger> createState() => _FpsLoggerState();
}
class _FpsLoggerState extends State<FpsLogger> {
  int _frames = 0; DateTime _last = DateTime.now();
  @override void initState() { super.initState(); _tick(); }
  void _tick() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _frames++;
      final now = DateTime.now();
      if (now.difference(_last).inMilliseconds >= 1000) {
        // ignore: avoid_print
        print('[fps] $_frames');
        _frames = 0; _last = now;
      }
      if (mounted) _tick();
    });
  }
  @override Widget build(BuildContext c) => widget.child;
}

class PrismCard extends StatelessWidget {
  final Widget? child; final EdgeInsetsGeometry? margin;
  final Color? color; final double? elevation;
  final ShapeBorder? shape; final Clip? clipBehavior;
  const PrismCard({super.key, this.child, this.margin, this.color,
    this.elevation, this.shape, this.clipBehavior});
  @override Widget build(BuildContext c) => Padding(
    padding: margin ?? const EdgeInsets.all(4),
    child: prism.Card(child: child ?? const SizedBox.shrink()));
}

class PrismListTile extends StatelessWidget {
  final Widget? leading, title, subtitle, trailing;
  final VoidCallback? onTap; final bool dense, selected;
  final double? minTileHeight; final Color? hoverColor;
  final EdgeInsetsGeometry? contentPadding;
  final VisualDensity? visualDensity; final ShapeBorder? shape;
  final Color? tileColor, selectedTileColor, iconColor, textColor;
  final double? minLeadingWidth, horizontalTitleGap, minVerticalPadding;
  final bool? enabled; final MouseCursor? mouseCursor;
  const PrismListTile({super.key, this.leading, this.title, this.subtitle,
    this.trailing, this.onTap, this.dense = false, this.selected = false,
    this.contentPadding, this.visualDensity, this.shape, this.tileColor,
    this.selectedTileColor, this.iconColor, this.textColor,
    this.minLeadingWidth, this.horizontalTitleGap, this.minVerticalPadding,
    this.enabled, this.mouseCursor, this.minTileHeight, this.hoverColor});
  @override Widget build(BuildContext c) => GestureDetector(
    behavior: HitTestBehavior.opaque, onTap: onTap,
    child: Padding(
      padding: contentPadding ??
          EdgeInsets.symmetric(horizontal: 16, vertical: dense ? 4 : 8),
      child: Row(children: [
        if (leading != null) ...[leading!, const SizedBox(width: 12)],
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [?title, ?subtitle])),
        ?trailing,
      ])));
}

class PrismTextButton extends StatelessWidget {
  static ButtonStyle styleFrom({Color? foregroundColor, Color? backgroundColor,
    EdgeInsetsGeometry? padding, Size? minimumSize, TextStyle? textStyle,
    MaterialTapTargetSize? tapTargetSize, ShapeBorder? shape,
    BorderSide? side, double? elevation}) => const ButtonStyle();
  const PrismTextButton.icon({super.key, required this.onPressed,
    required Widget icon, required Widget label, this.style, this.onLongPress})
      : child = label;
  final VoidCallback? onPressed; final Widget child;
  final ButtonStyle? style; final VoidCallback? onLongPress;
  const PrismTextButton({super.key, required this.onPressed,
    required this.child, this.style, this.onLongPress});
  @override Widget build(BuildContext c) => GestureDetector(
    behavior: HitTestBehavior.opaque, onTap: onPressed,
    onLongPress: onLongPress,
    child: Padding(padding: const EdgeInsets.symmetric(
      horizontal: 12, vertical: 8), child: child));
}

class PrismFilledButton extends StatelessWidget {
  static ButtonStyle styleFrom({Color? foregroundColor, Color? backgroundColor,
    EdgeInsetsGeometry? padding, Size? minimumSize, TextStyle? textStyle,
    MaterialTapTargetSize? tapTargetSize, ShapeBorder? shape,
    BorderSide? side, double? elevation}) => const ButtonStyle();
  final VoidCallback? onPressed; final Widget child;
  final ButtonStyle? style;
  const PrismFilledButton({super.key, required this.onPressed,
    required this.child, this.style});
  const PrismFilledButton.icon({super.key, required this.onPressed,
    required Widget icon, required Widget label, this.style})
      : child = label;
  @override Widget build(BuildContext c) => prism.Card(
    onPressed: onPressed,
    child: Padding(padding: const EdgeInsets.symmetric(
      horizontal: 16, vertical: 10), child: child));
}

class PrismIconButton extends StatelessWidget {
  final VoidCallback? onPressed; final Widget icon;
  final String? tooltip; final double? iconSize;
  final Color? color; final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints; final ButtonStyle? style;
  final VisualDensity? visualDensity;
  const PrismIconButton({super.key, required this.onPressed,
    required this.icon, this.tooltip, this.iconSize, this.color,
    this.padding, this.constraints, this.style, this.visualDensity});
  @override Widget build(BuildContext c) => GestureDetector(
    behavior: HitTestBehavior.opaque, onTap: onPressed,
    child: Padding(padding: padding ?? const EdgeInsets.all(8),
      child: icon));
}

class PrismSwitch extends StatelessWidget {
  final bool value; final ValueChanged<bool>? onChanged;
  final Color? activeColor, activeThumbColor, activeTrackColor;
  const PrismSwitch({super.key, required this.value, required this.onChanged,
    this.activeColor, this.activeThumbColor, this.activeTrackColor});
  @override Widget build(BuildContext c) =>
      prism.Switch(value: value, onChanged: onChanged);
}

class PrismDivider extends StatelessWidget {
  final double? height, thickness, indent, endIndent;
  final Color? color;
  const PrismDivider({super.key, this.height, this.thickness, this.indent,
    this.endIndent, this.color});
  @override Widget build(BuildContext c) => Padding(
    padding: EdgeInsets.only(left: indent ?? 0, right: endIndent ?? 0),
    child: prism.Divider(height: height ?? 16));
}

class PrismProgress extends StatelessWidget {
  final Color? color; final double? value, strokeWidth;
  const PrismProgress({super.key, this.color, this.value, this.strokeWidth});
  @override Widget build(BuildContext c) =>
      const SizedBox(width: 24, height: 24, child: prism.LoadingBar(active: true));
}

class PrismLinearProgress extends StatelessWidget {
  final double? value, minHeight;
  final Color? backgroundColor, color;
  final Animation<Color?>? valueColor;
  const PrismLinearProgress({super.key, this.value, this.minHeight,
    this.backgroundColor, this.color, this.valueColor});
  @override Widget build(BuildContext c) =>
      prism.LinearProgressIndicator(value: value);
}

class PrismAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget? title, leading;
  final List<Widget>? actions;
  final Color? backgroundColor, foregroundColor;
  final double? toolbarHeight, elevation;
  final bool automaticallyImplyLeading, centerTitle;
  final IconThemeData? iconTheme;
  final TextStyle? titleTextStyle;
  const PrismAppBar({super.key, this.title, this.leading, this.actions,
    this.backgroundColor, this.foregroundColor, this.toolbarHeight,
    this.elevation, this.automaticallyImplyLeading = true,
    this.centerTitle = false, this.iconTheme, this.titleTextStyle});
  @override Size get preferredSize => Size.fromHeight(toolbarHeight ?? 56);
  @override Widget build(BuildContext c) => SafeArea(bottom: false,
    child: SizedBox(height: preferredSize.height, child: Row(children: [
      if (leading != null) leading!
      else if (automaticallyImplyLeading && Navigator.of(c).canPop())
        PrismIconButton(icon: const Text('‹',
          style: TextStyle(fontSize: 28)),
          onPressed: () => Navigator.of(c).maybePop()),
      if (title != null) Expanded(child: title!),
      ...?actions,
    ])));
}

class PrismScaffold extends StatelessWidget {
  final PreferredSizeWidget? appBar;
  final Widget? body, floatingActionButton, bottomNavigationBar, drawer;
  final Color? backgroundColor;
  final bool extendBody, resizeToAvoidBottomInset;
  const PrismScaffold({super.key, this.appBar, this.body,
    this.floatingActionButton, this.bottomNavigationBar, this.drawer,
    this.backgroundColor, this.extendBody = false,
    this.resizeToAvoidBottomInset = true});
  @override Widget build(BuildContext c) => ColoredBox(
    color: backgroundColor ?? const Color(0xFF000000),
    child: Stack(children: [
      Column(children: [
        if (appBar != null) appBar!,
        Expanded(child: body ?? const SizedBox.shrink()),
        if (bottomNavigationBar != null) bottomNavigationBar!,
      ]),
      if (floatingActionButton != null) Positioned(
        right: 16, bottom: 96, child: floatingActionButton!),
    ]));
}

class PrismFab extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget? icon, label, child;
  final Color? backgroundColor, foregroundColor;
  const PrismFab({super.key, this.onPressed, this.icon, this.label,
    this.child, this.backgroundColor, this.foregroundColor});
  const PrismFab.extended({super.key, this.onPressed, this.icon, this.label,
    this.backgroundColor, this.foregroundColor}) : child = null;
  @override Widget build(BuildContext c) => prism.Card(
    onPressed: onPressed,
    child: Padding(padding: const EdgeInsets.symmetric(
      horizontal: 16, vertical: 12),
      child: child ?? Row(mainAxisSize: MainAxisSize.min,
        children: [?icon, if (icon != null && label != null)
          const SizedBox(width: 8), ?label])));
}

class PrismAlertDialog extends StatelessWidget {
  final Widget? title, content;
  final List<Widget>? actions;
  final EdgeInsetsGeometry? contentPadding, titlePadding, actionsPadding;
  final ShapeBorder? shape;
  final Color? backgroundColor;
  const PrismAlertDialog({super.key, this.title, this.content, this.actions,
    this.contentPadding, this.titlePadding, this.actionsPadding, this.shape,
    this.backgroundColor});
  @override Widget build(BuildContext c) => Center(child: Padding(
    padding: const EdgeInsets.all(24),
    child: prism.Card(child: Padding(padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (title != null) title!,
          if (content != null) ...[const SizedBox(height: 12), content!],
          if (actions != null) ...[const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.end,
              children: actions!)],
        ])))));
}

class PrismInkWell extends StatelessWidget {
  final VoidCallback? onTap, onLongPress, onDoubleTap;
  final Widget? child;
  final BorderRadius? borderRadius;
  final Color? splashColor, highlightColor, hoverColor;
  final ShapeBorder? customBorder;
  const PrismInkWell({super.key, this.onTap, this.onLongPress,
    this.onDoubleTap, this.child, this.borderRadius, this.splashColor,
    this.highlightColor, this.hoverColor, this.customBorder});
  @override Widget build(BuildContext c) => GestureDetector(
    behavior: HitTestBehavior.opaque, onTap: onTap,
    onLongPress: onLongPress, onDoubleTap: onDoubleTap, child: child);
}

class PrismRefresh extends StatelessWidget {
  final Future<void> Function() onRefresh;
  final Widget child;
  final Color? color, backgroundColor;
  final double displacement, edgeOffset;
  const PrismRefresh({super.key, required this.onRefresh, required this.child,
    this.color, this.backgroundColor, this.displacement = 40,
    this.edgeOffset = 0});
  @override Widget build(BuildContext c) => NotificationListener<
      OverscrollNotification>(
    onNotification: (n) {
      if (n.overscroll < -60) onRefresh();
      return false;
    }, child: child);
}

class PrismAvatar extends StatelessWidget {
  final double? radius;
  final Color? backgroundColor, foregroundColor;
  final ImageProvider? backgroundImage, foregroundImage;
  final Widget? child;
  const PrismAvatar({super.key, this.radius, this.backgroundColor,
    this.foregroundColor, this.backgroundImage, this.foregroundImage,
    this.child});
  @override Widget build(BuildContext c) {
    final r = radius ?? 20;
    return Container(width: r * 2, height: r * 2,
      decoration: BoxDecoration(shape: BoxShape.circle,
        color: backgroundColor,
        image: backgroundImage == null ? null
            : DecorationImage(image: backgroundImage!, fit: BoxFit.cover)),
      alignment: Alignment.center, child: child);
  }
}
