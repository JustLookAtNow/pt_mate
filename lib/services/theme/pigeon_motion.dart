import 'package:material_ui/material_ui.dart';

/// 按压短、回弹轻，面板退出比进入快。只给缩放使用带回弹的曲线。
abstract final class PigeonMotion {
  static const press = Duration(milliseconds: 90);
  static const release = Duration(milliseconds: 200);
  static const enter = Duration(milliseconds: 240);
  static const exit = Duration(milliseconds: 180);
  static const easeOut = Cubic(.2, .75, .3, 1);
  static const easeIn = Cubic(.42, 0, .8, 1);
  static const spring = Cubic(.22, 1.35, .38, 1);

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static Duration duration(BuildContext context, Duration value) =>
      reduced(context) ? Duration.zero : value;

  static Widget pressScale(
    BuildContext context, {
    required bool pressed,
    required Widget? child,
    double scale = .955,
  }) => AnimatedScale(
    scale: pressed && !reduced(context) ? scale : 1,
    duration: duration(context, pressed ? press : release),
    curve: pressed ? easeOut : spring,
    child: child,
  );

  static AnimationStyle sheet(BuildContext context) => reduced(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 280),
          reverseDuration: exit,
          curve: easeOut,
          reverseCurve: easeIn,
        );

  static AnimationStyle menu(BuildContext context) => reduced(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: release,
          curve: Curves.easeOutQuad,
          reverseCurve: Curves.easeInQuad,
        );
}
