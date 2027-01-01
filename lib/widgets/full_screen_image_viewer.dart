import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'pigeon_zoom_view.dart';

// 图片查看器（叠加层模式）
class FullScreenImageViewer extends StatelessWidget {
  final Uint8List imageData;

  final Widget? caption;

  const FullScreenImageViewer.memory({
    super.key,
    required this.imageData,
    this.caption,
  });

  Widget _buildImage() {
    return Image.memory(
      imageData,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stack) => const Center(
        child: Text('图片加载失败', style: TextStyle(color: Colors.white)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final image = Center(child: PigeonZoomView(child: _buildImage()));
    return GestureDetector(
      onTap: () => Navigator.of(context).pop(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: caption == null
            ? image
            : Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  ClipRect(child: image),
                  SafeArea(
                    top: false,
                    minimum: const EdgeInsets.only(bottom: 24),
                    child: caption!,
                  ),
                ],
              ),
      ),
    );
  }
}
