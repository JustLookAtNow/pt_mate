import 'package:material_ui/material_ui.dart';

import '../services/theme/app_tokens.dart';
import '../services/theme/pigeon_motion.dart';
import 'pigeon_swipe_feedback.dart';
import 'pigeon_transitions.dart';

class PigeonSwipeAction {
  const PigeonSwipeAction({
    required this.icon,
    required this.label,
    required this.background,
    required this.onTap,
    this.foreground = PigeonPalette.ink,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback? onTap;
}

/// 左滑露出操作，松手只决定菜单是否展开。点击操作后收回卡片。
class PigeonSwipeMenu extends StatefulWidget {
  const PigeonSwipeMenu({
    super.key,
    required this.child,
    required this.actions,
    this.onTap,
    this.onLongPress,
    this.leftSwipeWarning,
  });

  final Widget child;
  final List<PigeonSwipeAction> actions;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? leftSwipeWarning;

  @override
  State<PigeonSwipeMenu> createState() => _PigeonSwipeMenuState();
}

class _PigeonSwipeMenuState extends State<PigeonSwipeMenu>
    with SingleTickerProviderStateMixin {
  static const _actionWidth = 64.0;
  static const _overpull = 18.0;
  late final _offset = AnimationController.unbounded(vsync: this);
  double? _dragStart;
  double _pull = 0;
  bool _warning = false;
  double get _width => widget.actions.length * _actionWidth;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _settle(bool open, {double velocity = 0}) {
    PigeonSwipeMotion.settle(
      context,
      _offset,
      open ? _width : 0,
      velocity: velocity,
    );
  }

  void _close() {
    if (_warning) setState(() => _warning = false);
    _settle(false);
  }

  void _start(DragStartDetails details) {
    _offset.stop();
    _dragStart = _offset.value.clamp(0.0, _width);
    _pull = 0;
    if (_warning) setState(() => _warning = false);
  }

  void _update(DragUpdateDetails details) {
    _pull -= details.delta.dx;
    final distance = _dragStart! + _pull;
    if (distance <= _width || PigeonMotion.reduced(context)) {
      _offset.value = distance.clamp(0.0, _width);
    } else {
      _offset.value =
          _width +
          PigeonSwipeMotion.stretch(
            distance - _width,
            _width == 0 ? PigeonSwipeMotion.blockedLimit : _overpull,
          );
    }
  }

  void _end(DragEndDetails details) {
    if (_dragStart == null) return;
    final speed = details.primaryVelocity ?? 0;
    final open =
        _width > 0 &&
        (speed.abs() > 300 ? speed < 0 : _offset.value > _width * .3);
    if (widget.leftSwipeWarning != null &&
        _dragStart == 0 &&
        _pull >= PigeonSwipeMotion.threshold(context.size!.width)) {
      setState(() => _warning = true);
    }
    _dragStart = null;
    _settle(open, velocity: -speed);
  }

  void _cancel() {
    if (_dragStart == null) return;
    _dragStart = null;
    _settle(false);
  }

  Widget _action(PigeonSwipeAction action) {
    final colors = Theme.of(context).colorScheme;
    final enabled = action.onTap != null;
    final foreground = enabled ? action.foreground : colors.onSurfaceVariant;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Material(
          color: enabled ? action.background : colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: !enabled
                ? null
                : () {
                    _close();
                    action.onTap!();
                  },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                Icon(action.icon, color: foreground, size: 22),
                Text(
                  action.label,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = _width;
    final canSwipe = width > 0 || widget.leftSwipeWarning != null;
    final warning = widget.leftSwipeWarning;
    final reduced = PigeonMotion.reduced(context);
    late final buttons = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widget.actions.map(_action).toList(),
    );
    return Listener(
      onPointerCancel: (_) => _cancel(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _offset.value > 0 ? _close() : widget.onTap?.call(),
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                if (_offset.value == 0) widget.onLongPress!();
              },
        onHorizontalDragStart: canSwipe ? _start : null,
        onHorizontalDragUpdate: canSwipe ? _update : null,
        onHorizontalDragEnd: canSwipe ? _end : null,
        onHorizontalDragCancel: canSwipe ? _cancel : null,
        child: ClipRect(
          child: AnimatedBuilder(
            animation: _offset,
            child: PigeonPress(child: widget.child),
            builder: (context, child) {
              final offset = _offset.value;
              final pressure = reduced
                  ? 0.0
                  : ((offset - width) / _overpull).clamp(0.0, 1.0);
              return Stack(
                children: [
                  if (offset > 5 && width == 0)
                    Positioned(
                      top: 4,
                      bottom: 4,
                      right: 4,
                      width: offset - 4,
                      child: const PigeonSwipeLimit(),
                    ),
                  if (offset > 0 && width > 0)
                    Positioned(
                      right: (offset - width).clamp(-width, 0.0),
                      top: 4,
                      bottom: 4,
                      // 超过全开位置后只延展按钮背景，文字与图标保持原比例。
                      width: offset > width ? offset : width,
                      child: buttons,
                    ),
                  PigeonSwipeMotion.slide(
                    offset: -offset,
                    pressure: pressure,
                    child: IgnorePointer(ignoring: offset > 0, child: child),
                  ),
                  if (_warning && warning != null)
                    Positioned.fill(
                      right: width,
                      child: PigeonSwipeWarning(
                        message: warning,
                        onDismissed: () => setState(() => _warning = false),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
