import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';
import 'pigeon_motion.dart';

abstract final class PigeonButtons {
  static final feedback = ButtonStyle(
    animationDuration: PigeonMotion.press,
    foregroundBuilder: (context, states, child) => PigeonMotion.pressScale(
      context,
      pressed: states.contains(WidgetState.pressed),
      child: child,
    ),
  );

  static final icon = feedback.copyWith(
    iconSize: const WidgetStatePropertyAll(22),
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.padded,
    foregroundBuilder: (context, states, child) => PigeonMotion.pressScale(
      context,
      pressed: states.contains(WidgetState.pressed),
      scale: .88,
      child: child,
    ),
  );

  static WidgetStateProperty<double> elevation(double resting) =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return 0;
        if (states.contains(WidgetState.pressed)) return resting / 3;
        if (states.contains(WidgetState.hovered)) return resting + 1;
        return resting;
      });

  static ButtonStyle capsule(
    ColorScheme colors,
    Color shadow, {
    required bool primary,
  }) {
    final dark = colors.brightness == Brightness.dark;
    return feedback.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(56, 44)),
      tapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
      iconSize: const WidgetStatePropertyAll(20),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return colors.onSurface.withValues(alpha: .42);
        }
        return primary ? PigeonPalette.ink : colors.onSurface;
      }),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return colors.surfaceContainerHigh;
        }
        return primary ? PigeonPalette.orange : colors.surfaceContainerLowest;
      }),
      elevation: elevation(primary ? 3 : 2),
      shadowColor: WidgetStatePropertyAll(shadow),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      side: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return BorderSide(
            color: dark ? PigeonPalette.gold : PigeonPalette.ink,
            width: 2,
            strokeAlign: BorderSide.strokeAlignOutside,
          );
        }
        return BorderSide(
          color: primary
              ? Colors.transparent
              : Colors.white.withValues(alpha: dark ? .18 : .75),
        );
      }),
      backgroundBuilder: primary ? _primarySurface : null,
    );
  }

  // 将渐变绘在 Material 上，水波与焦点反馈才能显示在它的上方。
  static Widget _primarySurface(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => Ink(
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      gradient: states.contains(WidgetState.disabled)
          ? null
          : PigeonPalette.orangeGradient,
    ),
    child: child,
  );

  static ButtonStyle solid(Color background, Color foreground) =>
      FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        backgroundBuilder: (_, _, child) => child!,
      );

  static ButtonStyle destructive(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return solid(colors.error, colors.onError);
  }
}
