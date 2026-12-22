import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'torrent_cover_caption.dart';

class TorrentCoverActions {
  final bool supportsCollection;
  final bool collected;
  final bool supportsDownload;
  final Future<void> Function()? onCollection;
  final Future<void> Function()? onDownload;

  const TorrentCoverActions({
    this.supportsCollection = false,
    this.collected = false,
    this.supportsDownload = true,
    this.onCollection,
    this.onDownload,
  });
}

/// 种子封面画廊查看器：支持左右翻页查看相邻种子封面。
///
/// 宿主通过 [loadCover] 提供指定位置的数据，通过 [onPageChanged]
/// 感知翻页（用于联动滚动背后的列表）。
/// 图片处于原始尺寸（未放大/未平移）时，上下滑动等同点击上一个/下一个按钮
/// （向上滑 = 下一个，向下滑 = 上一个）。
class TorrentCoverGalleryViewer extends StatefulWidget {
  /// 动态获取当前条目数；宿主列表追加数据后返回值会随之增大。
  final int Function() itemCount;
  final int initialIndex;

  /// 列表已显示的封面，打开画廊时可直接复用。
  final Uint8List? initialImageData;

  /// 加载指定位置的封面数据；返回 null 表示无法加载（如条目已被移除）。
  final Future<Uint8List?> Function(int position) loadCover;

  /// 获取指定位置的种子标题（用于底部信息展示）。
  final String Function(int position) titleFor;
  final String Function(int position)? subtitleFor;

  /// 获取当前条目的操作和收藏状态。
  final TorrentCoverActions? Function(int position)? actionsFor;

  /// 翻页回调（position 为新位置）。
  final ValueChanged<int>? onPageChanged;

  /// 宿主是否还可能加载到更多数据（如下一页）。
  final bool Function()? hasMore;

  /// 请求宿主加载下一页数据；宿主需自行做防并发处理。
  final Future<void> Function()? onLoadMore;

  const TorrentCoverGalleryViewer({
    super.key,
    required this.itemCount,
    required this.initialIndex,
    this.initialImageData,
    required this.loadCover,
    required this.titleFor,
    this.subtitleFor,
    this.actionsFor,
    this.onPageChanged,
    this.hasMore,
    this.onLoadMore,
  });

  @override
  State<TorrentCoverGalleryViewer> createState() =>
      _TorrentCoverGalleryViewerState();
}

class _TorrentCoverGalleryViewerState extends State<TorrentCoverGalleryViewer> {
  /// 滑动翻页阈值：累计垂直位移或结束速度超过任一阈值即视为一次滑动。
  static const double _swipeDistanceThreshold = 60;
  static const double _swipeVelocityThreshold = 300;

  /// 位移小于该值时改用速度方向判断翻页方向。
  static const double _swipeDirectionDeadZone = 20;

  final TransformationController _transformationController =
      TransformationController();
  final FocusNode _focusNode = FocusNode();

  late int _position;
  Uint8List? _imageData;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  Object? _error;
  int _requestToken = 0;
  bool _neighborsPreloaded = false;

  /// 图片是否被变换（放大/缩小/平移）；未变换时上下滑动用于翻页。
  bool _isTransformed = false;
  final Set<int> _activePointers = {};
  bool _canSwipe = false;
  Offset _swipeStart = Offset.zero;
  Offset _swipeDelta = Offset.zero;
  VelocityTracker? _swipeVelocityTracker;

  @override
  void initState() {
    super.initState();
    _position = widget.initialIndex;
    _focusNode.requestFocus();
    _transformationController.addListener(_handleTransformChanged);
    _imageData = widget.initialImageData;
    if (_imageData == null) {
      _loadCurrent();
    } else {
      _isLoading = false;
      _preloadNeighbors();
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _transformationController.removeListener(_handleTransformChanged);
    _transformationController.dispose();
    super.dispose();
  }

  /// 变换状态变化时刷新：只有回到原始尺寸才重新允许滑动翻页。
  void _handleTransformChanged() {
    final transformed =
        (_transformationController.value.getMaxScaleOnAxis() - 1).abs() > 0.001;
    if (!mounted || transformed == _isTransformed) return;
    setState(() => _isTransformed = transformed);
  }

  void _resetZoom() {
    _transformationController.value = Matrix4.identity();
  }

  Future<void> _fetch(int position, {required bool silent}) async {
    final token = ++_requestToken;
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
        _imageData = null;
      });
    }
    try {
      final data = await widget.loadCover(position);
      if (!mounted || token != _requestToken) return;
      if (!silent) {
        setState(() {
          _imageData = data;
          _isLoading = false;
          _error = data == null ? 'missing' : null;
        });
      }
    } catch (e) {
      if (!mounted || token != _requestToken || silent) return;
      setState(() {
        _error = e;
        _isLoading = false;
      });
    }
  }

  void _preloadNeighbors() {
    if (_neighborsPreloaded) return;
    _neighborsPreloaded = true;
    // 前一张通常已在内存缓存（用户刚从列表点开），后一张预取即可
    if (_position + 1 < widget.itemCount()) {
      widget.loadCover(_position + 1).then((_) {}, onError: (_) {});
    }
  }

  void _loadCurrent() {
    _fetch(_position, silent: false);
    _preloadNeighbors();
  }

  void _goTo(int position) {
    if (position < 0 || position >= widget.itemCount()) return;
    if (position == _position) return;
    setState(() {
      _position = position;
    });
    _resetZoom();
    _loadCurrent();
    widget.onPageChanged?.call(position);
  }

  /// 翻到下一张；已到已知末尾且宿主还有更多数据时先请求加载。
  void _goNext() {
    if (_position + 1 < widget.itemCount()) {
      _goTo(_position + 1);
      return;
    }
    if (widget.hasMore?.call() ?? false) {
      _goToNextWithLoadMore();
    }
  }

  void _goPrev() {
    _goTo(_position - 1);
  }

  void _handlePointerDown(PointerDownEvent event) {
    _activePointers.add(event.pointer);
    if (_activePointers.length > 1) {
      // 多指手势一旦开始，剩余单指的移动也不能触发翻页。
      _canSwipe = false;
      _swipeVelocityTracker = null;
      return;
    }
    _canSwipe = !_isTransformed;
    _swipeStart = event.position;
    _swipeDelta = Offset.zero;
    _swipeVelocityTracker = _canSwipe
        ? (VelocityTracker.withKind(event.kind)
            ..addPosition(event.timeStamp, event.position))
        : null;
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_canSwipe) return;
    _swipeDelta = event.position - _swipeStart;
    _swipeVelocityTracker?.addPosition(event.timeStamp, event.position);
  }

  void _handlePointerUp(PointerUpEvent event) {
    _activePointers.remove(event.pointer);
    if (_activePointers.isNotEmpty) return;

    final canSwipe = _canSwipe;
    final delta = _swipeDelta;
    final velocity =
        _swipeVelocityTracker?.getVelocity().pixelsPerSecond.dy ?? 0;
    _canSwipe = false;
    _swipeVelocityTracker = null;
    if (!canSwipe ||
        delta.distance <= kTouchSlop ||
        delta.dy.abs() <= delta.dx.abs()) {
      return;
    }
    final dy = delta.dy;
    if (dy.abs() <= _swipeDistanceThreshold &&
        velocity.abs() <= _swipeVelocityThreshold) {
      return;
    }
    // 方向以位移为主，位移过小时用结束速度兜底
    final bool? goNext;
    if (dy.abs() >= _swipeDirectionDeadZone) {
      // 向上滑（dy < 0）为下一个，向下滑为上一个
      goNext = dy < 0;
    } else if (velocity != 0) {
      goNext = velocity < 0;
    } else {
      goNext = null;
    }
    if (goNext == null) return;
    if (goNext) {
      _goNext();
    } else {
      _goPrev();
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    _activePointers.remove(event.pointer);
    _canSwipe = false;
    _swipeVelocityTracker = null;
  }

  /// 已翻到已知末尾但宿主可能还有下一页时，请求加载后继续前进。
  Future<void> _goToNextWithLoadMore() async {
    if (_isLoadingMore) return;
    final loadMore = widget.onLoadMore;
    if (loadMore == null) return;

    setState(() => _isLoadingMore = true);
    try {
      await loadMore();
    } finally {
      if (mounted) {
        setState(() => _isLoadingMore = false);
      }
    }
    if (!mounted) return;

    if (_position + 1 < widget.itemCount()) {
      _goTo(_position + 1);
    } else {
      // 没有新增数据，仅刷新按钮可见性
      setState(() {});
    }
  }

  void _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    if (event.physicalKey == PhysicalKeyboardKey.arrowLeft) {
      _goPrev();
    } else if (event.physicalKey == PhysicalKeyboardKey.arrowRight) {
      _goNext();
    }
  }

  void _onDoubleTapAt(Offset position) {
    if (_isTransformed) {
      _resetZoom();
    } else {
      const double scale = 2.0;
      final Matrix4 matrix = Matrix4.identity()
        ..setEntry(0, 3, -position.dx)
        ..setEntry(1, 3, -position.dy);
      final Matrix4 scaleMatrix = Matrix4.identity()
        ..setEntry(0, 0, scale)
        ..setEntry(1, 1, scale);
      final Matrix4 translateBack = Matrix4.identity()
        ..setEntry(0, 3, position.dx)
        ..setEntry(1, 3, position.dy);
      _transformationController.value = translateBack * scaleMatrix * matrix;
    }
  }

  Future<void> _runAction(Future<void> Function() action) async {
    final operation = action();
    if (mounted) setState(() {});
    try {
      await operation;
    } finally {
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final canPrev = _position > 0;
    final canNext =
        _position + 1 < widget.itemCount() || (widget.hasMore?.call() ?? false);
    final actions = widget.actionsFor?.call(_position);

    return KeyboardListener(
      focusNode: _focusNode,
      onKeyEvent: _handleKey,
      child: GestureDetector(
        onTap: () => Navigator.of(context).pop(),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              SizedBox.expand(
                child: ClipRect(
                  // 只观察指针，不参与手势竞争，确保原尺寸下也能直接双指缩放。
                  child: Listener(
                    onPointerDown: _handlePointerDown,
                    onPointerMove: _handlePointerMove,
                    onPointerUp: _handlePointerUp,
                    onPointerCancel: _handlePointerCancel,
                    child: Stack(
                      children: [
                        // 半透明遮罩，点击任意空白处关闭
                        const ColoredBox(color: Colors.black54),
                        Center(
                          child: GestureDetector(
                            onDoubleTapDown: (details) =>
                                _onDoubleTapAt(details.localPosition),
                            child: InteractiveViewer(
                              transformationController:
                                  _transformationController,
                              panEnabled: _isTransformed,
                              minScale: 0.5,
                              maxScale: 5.0,
                              boundaryMargin: const EdgeInsets.all(
                                double.infinity,
                              ),
                              constrained: true,
                              clipBehavior: Clip.none,
                              child: _buildImage(),
                            ),
                          ),
                        ),
                        if (canPrev)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _NavButton(
                              icon: Icons.chevron_left,
                              tooltip: '上一个',
                              onPressed: _goPrev,
                            ),
                          ),
                        if (canNext)
                          Align(
                            alignment: Alignment.centerRight,
                            child: _isLoadingMore
                                ? const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 28,
                                    ),
                                    child: SizedBox(
                                      width: 28,
                                      height: 28,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    ),
                                  )
                                : _NavButton(
                                    icon: Icons.chevron_right,
                                    tooltip: '下一个',
                                    onPressed: _goNext,
                                  ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              // 标题和操作悬浮于底部，不参与封面的尺寸计算。
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TorrentCoverCaption(
                        key: ValueKey(_position),
                        title: widget.titleFor(_position),
                        subtitle: widget.subtitleFor?.call(_position) ?? '',
                        page: '  (${_position + 1} / ${widget.itemCount()})',
                      ),
                      if (actions != null &&
                          (actions.supportsCollection ||
                              actions.supportsDownload)) ...[
                        const SizedBox(height: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (actions.supportsCollection)
                              _ActionButton(
                                icon: actions.collected
                                    ? Icons.favorite
                                    : Icons.favorite_border,
                                label: actions.collected ? '取消收藏' : '收藏',
                                onPressed: actions.onCollection == null
                                    ? null
                                    : () => _runAction(actions.onCollection!),
                              ),
                            if (actions.supportsCollection &&
                                actions.supportsDownload)
                              const SizedBox(width: 16),
                            if (actions.supportsDownload)
                              _ActionButton(
                                icon: Icons.download_outlined,
                                label: '下载',
                                onPressed: actions.onDownload == null
                                    ? null
                                    : () => _runAction(actions.onDownload!),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImage() {
    if (_isLoading) {
      return const Center(
        child: SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
        ),
      );
    }
    if (_error != null || _imageData == null) {
      return const Center(
        child: Text('图片加载失败', style: TextStyle(color: Colors.white)),
      );
    }
    return Image.memory(
      _imageData!,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stack) => const Center(
        child: Text('图片加载失败', style: TextStyle(color: Colors.white)),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  const _ActionButton({
    required this.icon,
    required this.label,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _NavButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.black.withValues(alpha: 0.4),
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(icon, color: Colors.white, size: 28),
            ),
          ),
        ),
      ),
    );
  }
}
