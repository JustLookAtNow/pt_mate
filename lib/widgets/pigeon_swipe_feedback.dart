import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/theme/pigeon_motion.dart';
import 'pigeon_notice.dart';

/// 位移用 dp，速度用 dp/s。过了操作点后手指仍能拉动卡片，但阻力逐渐增大。
abstract final class PigeonSwipeMotion {
  static const blockedLimit = 38.0;

  static double threshold(double width) => (width * .15).clamp(48.0, 72.0);

  static double stretch(double distance, double limit) =>
      limit * distance / (distance + limit);

  static final _spring = SpringDescription.withDurationAndBounce(
    duration: PigeonMotion.release,
    bounce: .36,
  );

  static TickerFuture settle(
    BuildContext context,
    AnimationController offset,
    double target, {
    double velocity = 0,
  }) {
    if (PigeonMotion.reduced(context) || offset.value == target) {
      return offset.animateTo(target, duration: Duration.zero);
    }
    return offset.animateWith(
      ScrollSpringSimulation(
        _spring,
        offset.value,
        target,
        velocity.clamp(-600.0, 600.0),
        tolerance: const Tolerance(distance: .35, velocity: 12),
      ),
    );
  }

  // 位移和形变共用同一个弹簧。复位时轻轻拉长一次，不额外启动动画。
  static Widget slide({
    required double offset,
    required double pressure,
    required Widget? child,
    bool fromLeft = false,
  }) => Transform.translate(
    offset: Offset(offset, 0),
    child: Transform.scale(
      scaleX: 1 - .018 * pressure,
      scaleY: 1 + .008 * pressure,
      alignment: fromLeft ? Alignment.centerRight : Alignment.centerLeft,
      child: child,
    ),
  );
}

/// 拉动受限的一侧时只露出警告图标，松手后再显示具体原因。
class PigeonSwipeLimit extends StatelessWidget {
  const PigeonSwipeLimit({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.lerp(
          colors.surfaceContainerLowest,
          NoticeKind.warning.color,
          .22,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Icon(
            NoticeKind.warning.icon,
            size: 18,
            color: colors.onSurface,
          ),
        ),
      ),
    );
  }
}

/// 只提示当前条目的能力限制，手势和按钮仍由下层卡片接收。
class PigeonSwipeWarning extends StatefulWidget {
  const PigeonSwipeWarning({
    super.key,
    required this.message,
    required this.onDismissed,
    this.fromLeft = false,
  });

  final String message;
  final VoidCallback onDismissed;
  final bool fromLeft;

  @override
  State<PigeonSwipeWarning> createState() => _PigeonSwipeWarningState();
}

class _PigeonSwipeWarningState extends State<PigeonSwipeWarning>
    with SingleTickerProviderStateMixin {
  // 减少动态效果时去掉晃动，保留阅读时间。
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void initState() {
    super.initState();
    _controller.forward().then((_) => widget.onDismissed());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? const Color(0xffffdf92) : const Color(0xff78400a);
    final reduced = PigeonMotion.reduced(context);
    return IgnorePointer(
      child: Align(
        alignment: widget.fromLeft ? Alignment.topLeft : Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (_, child) {
                if (reduced) return child!;
                final t = _controller.value;
                final enter = const Interval(
                  0,
                  .09,
                  curve: Curves.easeOut,
                ).transform(t);
                final exit = const Interval(
                  .85,
                  1,
                  curve: Curves.easeIn,
                ).transform(t);
                final shake = (t / .26).clamp(0.0, 1.0);
                final dx = 7 * (1 - shake) * math.sin(shake * 4 * math.pi);
                return Opacity(
                  opacity: enter * (1 - exit),
                  child: Transform.translate(
                    offset: Offset(widget.fromLeft ? -dx : dx, 0),
                    child: child,
                  ),
                );
              },
              child: Semantics(
                liveRegion: true,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: dark
                        ? const Color(0xff503714)
                        : const Color(0xffffefc3),
                    shape: StadiumBorder(
                      side: BorderSide(color: NoticeKind.warning.color),
                    ),
                    shadows: const [
                      BoxShadow(
                        color: Color(0x24101e46),
                        offset: Offset(0, 2),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        Icon(NoticeKind.warning.icon, color: ink, size: 16),
                        Text(
                          widget.message,
                          style: TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
