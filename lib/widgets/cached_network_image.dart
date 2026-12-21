import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../models/app_models.dart';
import '../services/image_http_client.dart';
import '../services/theme/app_tokens.dart';

/// 带缓存和请求头的网络图片组件
class CachedNetworkImage extends StatefulWidget {
  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final SiteConfig? siteConfig;

  /// 在图片字节加载完成后自定义最终展示。
  ///
  /// [image] 是组件默认构建的 `Image.memory`。
  final Widget Function(
    BuildContext context,
    Uint8List imageData,
    Widget image,
  )?
  imageBuilder;

  /// 与 Flutter 原生 `Image.loadingBuilder` 保持一致：
  /// 图片加载完成后仍会被调用一次，此时 [loadingProgress] 为 `null`。
  final Widget Function(
    BuildContext context,
    Widget child,
    ImageChunkEvent? loadingProgress,
  )?
  loadingBuilder;
  final Widget Function(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
  )?
  errorBuilder;

  const CachedNetworkImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit,
    this.siteConfig,
    this.imageBuilder,
    this.loadingBuilder,
    this.errorBuilder,
  });

  @visibleForTesting
  Image buildMemoryImage(Uint8List data) {
    return Image.memory(
      data,
      key: ObjectKey(data),
      // 路由恢复时可能需要重新解码。只在字节对象相同时保留上一帧。
      gaplessPlayback: true,
      width: width,
      height: height,
      fit: fit,
    );
  }

  @override
  State<CachedNetworkImage> createState() => _CachedNetworkImageState();
}

class _CachedNetworkImageState extends State<CachedNetworkImage> {
  Uint8List? _imageData;
  bool _isLoading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(CachedNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.siteConfig?.baseUrl != widget.siteConfig?.baseUrl ||
        oldWidget.siteConfig?.cookie != widget.siteConfig?.cookie) {
      _loadImage();
    }
  }

  Future<void> _loadImage() async {
    if (widget.imageUrl.isEmpty) {
      setState(() {
        _isLoading = false;
        _error = 'Empty URL';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
      _imageData = null;
    });

    try {
      final response = await ImageHttpClient.instance.fetchImage(
        widget.imageUrl,
        siteBaseUrl: widget.siteConfig?.baseUrl,
        siteCookie: widget.siteConfig?.cookie,
      );
      if (response.data != null && mounted) {
        setState(() {
          _imageData = Uint8List.fromList(response.data!);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return widget.errorBuilder?.call(context, _error!, null) ??
          _buildDefaultError(context);
    }

    if (_isLoading) {
      return widget.loadingBuilder?.call(
            context,
            SizedBox(width: widget.width, height: widget.height),
            ImageChunkEvent(cumulativeBytesLoaded: 0, expectedTotalBytes: null),
          ) ??
          _buildDefaultLoading(context);
    }

    if (_imageData != null) {
      final image = widget.buildMemoryImage(_imageData!);
      final built =
          widget.imageBuilder?.call(context, _imageData!, image) ?? image;

      return widget.loadingBuilder?.call(context, built, null) ?? built;
    }

    return widget.errorBuilder?.call(context, 'No image data', null) ??
        _buildDefaultError(context);
  }

  Widget _buildDefaultLoading(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: AppPlaceholderColors.bone(colorScheme),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '加载中',
            style: TextStyle(fontSize: 8, color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildDefaultError(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: AppPlaceholderColors.bone(colorScheme),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.image_outlined,
            size: 24,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 4),
          Text(
            '加载失败',
            style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
