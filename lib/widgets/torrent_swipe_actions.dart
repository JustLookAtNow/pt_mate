import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/theme/app_tokens.dart';
import '../services/theme/pigeon_motion.dart';
import 'pigeon_swipe_feedback.dart';

/// 松手达到阈值后执行操作，始终保留列表项并回到原位。
class TorrentSwipeActions extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final bool collected;
  final VoidCallback? onCollection;
  final VoidCallback? onDownload;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  // 站点不支持时才给出提示。批量操作等临时禁用只传空回调。
  final String? collectionWarning;
  final String? downloadWarning;

  const TorrentSwipeActions({
    super.key,
    required this.child,
    required this.enabled,
    required this.collected,
    this.onCollection,
    this.onDownload,
    this.onTap,
    this.onLongPress,
    this.collectionWarning,
    this.downloadWarning,
  });

  @override
  State<TorrentSwipeActions> createState() => _TorrentSwipeActionsState();
}

class _TorrentSwipeActionsState extends State<TorrentSwipeActions>
    with SingleTickerProviderStateMixin {
  late final _offset = AnimationController.unbounded(vsync: this);
  double _threshold = 0;
  double _drag = 0;
  bool _tracking = false;
  bool _returning = false;
  bool _notified = false;
  String? _warning;

  bool get _left =>
      widget.onCollection != null || widget.collectionWarning != null;
  bool get _right =>
      widget.onDownload != null || widget.downloadWarning != null;
  bool get _collection => _drag < 0;
  String? get _blocked =>
      _collection ? widget.collectionWarning : widget.downloadWarning;

  @override
  void didUpdateWidget(TorrentSwipeActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled ||
        (_drag < 0 &&
            (!_left ||
                oldWidget.collectionWarning != widget.collectionWarning)) ||
        (_drag > 0 &&
            (!_right || oldWidget.downloadWarning != widget.downloadWarning))) {
      _tracking = _returning = false;
      _drag = 0;
      _warning = null;
      _offset.value = 0;
    }
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _start(DragStartDetails details) {
    if (_returning) return;
    _tracking = true;
    _drag = 0;
    _notified = false;
    if (_warning != null) setState(() => _warning = null);
  }

  void _update(DragUpdateDetails details) {
    if (!_tracking) return;
    _drag += details.delta.dx;
    if (_collection ? !_left : !_right) _drag = 0;
    // 触发距离取手指位移，阻尼只作用于画面，回拉到阈值内仍可取消。
    final distance = _drag.abs();
    final blocked = _blocked != null;
    final reduced = PigeonMotion.reduced(context);
    final extent = blocked
        ? PigeonSwipeMotion.stretch(distance, PigeonSwipeMotion.blockedLimit)
        : distance <= _threshold
        ? distance
        : _threshold + PigeonSwipeMotion.stretch(distance - _threshold, 42);
    _offset.value = _drag.sign * extent;
    if (!_notified && !blocked && distance >= _threshold && !reduced) {
      _notified = true;
      HapticFeedback.selectionClick();
    }
  }

  Future<void> _finish({bool cancelled = false, double velocity = 0}) async {
    if (!_tracking) return;
    _tracking = false;
    _returning = true;
    final armed = !cancelled && _drag.abs() >= _threshold;
    final blocked = _blocked;
    if (armed && blocked != null) setState(() => _warning = blocked);
    try {
      await PigeonSwipeMotion.settle(
        context,
        _offset,
        0,
        velocity: velocity,
      ).orCancel;
    } on TickerCanceled {
      return;
    }
    _returning = false;
    if (!mounted || !widget.enabled || !armed || blocked != null) return;
    if (_collection) {
      widget.onCollection?.call();
    } else {
      widget.onDownload?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSwipe = widget.enabled && (_left || _right);
    final reduced = PigeonMotion.reduced(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _threshold = PigeonSwipeMotion.threshold(constraints.maxWidth);
        return Listener(
          // 已接管拖动后 PointerCancel 也可能进入 onEnd，取消时绝不执行操作。
          onPointerCancel: (_) => _finish(cancelled: true),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onHorizontalDragStart: canSwipe ? _start : null,
            onHorizontalDragUpdate: canSwipe ? _update : null,
            onHorizontalDragEnd: canSwipe
                ? (details) => _finish(velocity: details.primaryVelocity ?? 0)
                : null,
            onHorizontalDragCancel: canSwipe
                ? () => _finish(cancelled: true)
                : null,
            child: ClipRect(
              child: AnimatedBuilder(
                animation: _offset,
                child: widget.child,
                builder: (context, child) {
                  // 弹过原位时保留拖动方向，不能闪出另一侧的操作。
                  final revealed = _offset.value * _drag.sign;
                  final pressure = reduced
                      ? 0.0
                      : (revealed / _threshold).clamp(-.2, 1.0);
                  return Stack(
                    children: [
                      if (revealed > 5)
                        Positioned(
                          top: 4,
                          bottom: 4,
                          left: _collection ? null : 4,
                          right: _collection ? 4 : null,
                          width: revealed - 4,
                          child: _blocked != null
                              ? const PigeonSwipeLimit()
                              : _SwipeCue(
                                  collection: _collection,
                                  collected: widget.collected,
                                  progress: (_drag.abs() / _threshold).clamp(
                                    0.0,
                                    1.0,
                                  ),
                                ),
                        ),
                      PigeonSwipeMotion.slide(
                        offset: _offset.value,
                        pressure: pressure,
                        fromLeft: !_collection,
                        child: child,
                      ),
                      if (_warning != null)
                        Positioned.fill(
                          child: PigeonSwipeWarning(
                            message: _warning!,
                            fromLeft: !_collection,
                            onDismissed: () => setState(() => _warning = null),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SwipeCue extends StatelessWidget {
  const _SwipeCue({
    required this.collection,
    required this.collected,
    required this.progress,
  });

  final bool collection;
  final bool collected;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final armed = progress == 1;
    final accent = collection
        ? context.semanticColors.favorite
        : PigeonPalette.orange;
    final ink = collection ? colors.onSurface : PigeonPalette.ink;
    final icon = collection
        ? (collected != armed ? Icons.favorite : Icons.favorite_border)
        : Icons.download_outlined;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: collection
            ? null
            : LinearGradient.lerp(null, PigeonPalette.orangeGradient, progress),
        color: Color.lerp(
          colors.surfaceContainerLowest,
          accent,
          collection ? .20 : .65,
        ),
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                AnimatedScale(
                  duration: PigeonMotion.duration(
                    context,
                    PigeonMotion.release,
                  ),
                  curve: PigeonMotion.spring,
                  scale: armed || PigeonMotion.reduced(context) ? 1 : .84,
                  child: SizedBox.square(
                    dimension: 32,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: CircularProgressIndicator(
                            value: progress,
                            strokeWidth: 2,
                            color: collection ? accent : ink,
                          ),
                        ),
                        Icon(icon, size: 21, color: collection ? accent : ink),
                      ],
                    ),
                  ),
                ),
                Text(
                  collection ? (collected ? '取消收藏' : '收藏') : '下载',
                  style: TextStyle(
                    color: ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
