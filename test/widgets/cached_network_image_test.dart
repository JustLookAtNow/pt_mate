import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/widgets/cached_network_image.dart';

void main() {
  testWidgets('详情页挤出解码缓存后，返回首帧保留同一封面，换图时清空', (tester) async {
    const widget = CachedNetworkImage(imageUrl: 'https://example.org/a.jpg');
    final bytes = Uint8List(1);
    final other = Uint8List(1);
    final frame = (await tester.runAsync(() => createTestImage()))!;
    imageCache.putIfAbsent(
      MemoryImage(bytes),
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: frame))),
    );

    Widget page(bool visible, Uint8List data) => Directionality(
      textDirection: TextDirection.ltr,
      child: TickerMode(enabled: visible, child: widget.buildMemoryImage(data)),
    );
    RawImage displayed() => tester.widget<RawImage>(find.byType(RawImage));

    await tester.pumpWidget(page(true, bytes));
    await tester.pump();
    expect(displayed().image, isNotNull);
    await tester.pumpWidget(page(false, bytes));
    await tester.pump(const Duration(seconds: 8));

    // 模拟详情大图挤出缓存，下一帧解码尚未完成。
    expect(imageCache.evict(MemoryImage(bytes), includeLive: false), isTrue);
    for (final data in [bytes, other]) {
      imageCache.putIfAbsent(
        MemoryImage(data),
        () => OneFrameImageStreamCompleter(Completer<ImageInfo>().future),
      );
    }
    await tester.pumpWidget(page(true, bytes));
    expect(displayed().image, isNotNull);
    await tester.pumpWidget(page(true, other));
    expect(displayed().image, isNull);
  });
}
