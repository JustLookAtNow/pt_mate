import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

AppBar buildAccentAppBar(
  BuildContext context, {
  required Widget title,
  Widget? leading,
  List<Widget>? actions,
  bool automaticallyImplyLeading = true,
  TextStyle? titleTextStyle,
  double? toolbarHeight,
  double? leadingWidth,
  double? titleSpacing,
  PreferredSizeWidget? bottom,
}) {
  final theme = Theme.of(context);
  const foreground = AppAccentBanner.foreground;
  return AppBar(
    title: title,
    leading: leading,
    actions: actions,
    automaticallyImplyLeading: automaticallyImplyLeading,
    titleTextStyle:
        (titleTextStyle ??
                theme.appBarTheme.titleTextStyle ??
                theme.textTheme.titleLarge)
            ?.copyWith(color: foreground),
    toolbarHeight: toolbarHeight,
    leadingWidth: leadingWidth,
    titleSpacing: titleSpacing,
    bottom: bottom,
    backgroundColor: Colors.transparent,
    foregroundColor: foreground,
    iconTheme: const IconThemeData(color: foreground),
    actionsIconTheme: const IconThemeData(color: foreground),
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    systemOverlayStyle: SystemUiOverlayStyle.light,
    flexibleSpace: const AppAccentBanner(child: SizedBox.expand()),
  );
}

class AppAccentBanner extends StatelessWidget {
  const AppAccentBanner({
    super.key,
    required this.child,
    this.showArcs = true,
    this.tonal = false,
  });

  static const foreground = Colors.white;

  final Widget child;
  final bool showArcs;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final stops = tonal
        ? [
            Color.alphaBlend(
              colors.primary.withValues(alpha: 0.16),
              colors.surface,
            ),
            Color.alphaBlend(
              colors.primary.withValues(alpha: 0.055),
              colors.surface,
            ),
          ]
        : _toolbarColors(colors);
    final arcColor = tonal
        ? colors.primary.withValues(alpha: 0.20)
        : Colors.white.withValues(alpha: 0.13);

    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(colors: stops)),
      child: CustomPaint(
        painter: showArcs ? _BannerArcs(arcColor) : null,
        child: child,
      ),
    );
  }

  List<Color> _toolbarColors(ColorScheme colors) {
    final primary = HSLColor.fromColor(colors.primary);
    final accent = primary
        .withSaturation((primary.saturation + 0.18).clamp(0, 1))
        .withLightness(colors.brightness == Brightness.dark ? 0.35 : 0.47)
        .toColor();
    final end = accent.computeLuminance() > 0.18 ? colors.primary : accent;
    final bannerEnd = end.computeLuminance() > 0.18
        ? Color.lerp(end, Colors.black, 0.5)!
        : end;
    return [Color.lerp(bannerEnd, Colors.black, 0.25)!, bannerEnd];
  }
}

class _BannerArcs extends CustomPainter {
  const _BannerArcs(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final center = Offset(size.width - 45, -32);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke;
    for (final radius in [52.0, 76.0, 100.0]) {
      canvas.drawCircle(center, radius, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BannerArcs oldDelegate) => oldDelegate.color != color;
}
