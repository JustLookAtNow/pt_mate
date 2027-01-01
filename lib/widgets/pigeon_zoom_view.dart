import 'package:material_ui/material_ui.dart';

import '../services/theme/pigeon_motion.dart';

/// 单图和画廊共用双击缩放。手指开始拖动或捏合时立即交回控制权。
class PigeonZoomView extends StatefulWidget {
  const PigeonZoomView({
    super.key,
    required this.child,
    this.page,
    this.onZoomChanged,
  });

  final Widget child;
  final int? page;
  final ValueChanged<bool>? onZoomChanged;

  @override
  State<PigeonZoomView> createState() => _PigeonZoomViewState();
}

class _PigeonZoomViewState extends State<PigeonZoomView>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  final _zoom = Matrix4Tween();
  late final _controller = AnimationController(
    vsync: this,
    duration: PigeonMotion.enter,
  )..addListener(_tick);
  Offset _anchor = Offset.zero;
  bool _transformed = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_updateZoom);
  }

  void _updateZoom() {
    final transformed = (_transform.value.getMaxScaleOnAxis() - 1).abs() > .001;
    if (_transformed == transformed) return;
    setState(() => _transformed = transformed);
    widget.onZoomChanged?.call(transformed);
  }

  @override
  void didUpdateWidget(PigeonZoomView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page != oldWidget.page) {
      _controller.stop();
      _transform.value = Matrix4.identity();
    }
  }

  void _tick() {
    _transform.value = _zoom.transform(
      PigeonMotion.easeOut.transform(_controller.value),
    );
  }

  void _toggleZoom() {
    final target = Matrix4.identity();
    if (!_transformed) {
      // 两倍缩放时反向平移一个锚点距离，双击处在屏幕上保持不动。
      target
        ..setEntry(0, 0, 2)
        ..setEntry(1, 1, 2)
        ..setEntry(0, 3, -_anchor.dx)
        ..setEntry(1, 3, -_anchor.dy);
    }
    if (PigeonMotion.reduced(context)) {
      _transform.value = target;
      return;
    }
    _zoom
      ..begin = _transform.value
      ..end = target;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (details) => _anchor = details.localPosition,
    onDoubleTap: _toggleZoom,
    child: InteractiveViewer(
      transformationController: _transform,
      onInteractionStart: (_) => _controller.stop(),
      panEnabled: widget.onZoomChanged == null || _transformed,
      minScale: .5,
      maxScale: 5,
      boundaryMargin: const EdgeInsets.all(double.infinity),
      clipBehavior: Clip.none,
      child: widget.child,
    ),
  );
}
