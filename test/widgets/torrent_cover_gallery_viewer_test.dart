import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pt_mate/services/theme/pigeon_motion.dart';
import 'package:pt_mate/widgets/full_screen_image_viewer.dart';
import 'package:pt_mate/widgets/torrent_cover_caption.dart';
import 'package:pt_mate/widgets/torrent_cover_gallery_viewer.dart';

Uint8List _png(Color color) {
  final image = img.Image(width: 240, height: 320);
  img.fill(
    image,
    color: img.ColorRgba8(
      (color.r * 255.0).round().clamp(0, 255),
      (color.g * 255.0).round().clamp(0, 255),
      (color.b * 255.0).round().clamp(0, 255),
      255,
    ),
  );
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  final images = <Uint8List>[
    _png(const Color(0xFFFF0000)),
    _png(const Color(0xFF00FF00)),
    _png(const Color(0xFF0000FF)),
  ];

  Future<Uint8List?> loadCover(int position) async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (position < 0 || position >= images.length) return null;
    return images[position];
  }

  Widget buildViewer({
    int initialIndex = 0,
    String Function(int)? titleFor,
    String Function(int)? subtitleFor,
    ValueChanged<int>? onPageChanged,
    int Function()? itemCount,
    bool Function()? hasMore,
    Future<void> Function()? onLoadMore,
    TorrentCoverActions? Function(int)? actionsFor,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: TorrentCoverGalleryViewer(
          itemCount: itemCount ?? () => images.length,
          initialIndex: initialIndex,
          loadCover: loadCover,
          titleFor: titleFor ?? (p) => 'Title $p',
          subtitleFor: subtitleFor,
          actionsFor: actionsFor,
          onPageChanged: onPageChanged,
          hasMore: hasMore,
          onLoadMore: onLoadMore,
        ),
      ),
    );
  }

  /// 以对话框形式打开查看器，用于验证“保持打开/点击关闭”等弹窗级行为。
  Future<void> pumpViewerInDialog(
    WidgetTester tester, {
    int initialIndex = 0,
    ValueChanged<int>? onPageChanged,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierColor: Colors.black.withValues(alpha: 0.7),
                  builder: (_) => TorrentCoverGalleryViewer(
                    itemCount: () => images.length,
                    initialIndex: initialIndex,
                    loadCover: loadCover,
                    titleFor: (p) => 'Title $p',
                    onPageChanged: onPageChanged,
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    // 图片解码在测试时钟之外完成，等待后再发送多指事件，确保命中图片。
    await tester.runAsync(() async {
      await precacheImage(
        MemoryImage(images[initialIndex]),
        tester.element(find.byType(TorrentCoverGalleryViewer)),
      );
    });
    await tester.pumpAndSettle();
  }

  TransformationController controllerFor(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!;

  Future<void> pinch(
    WidgetTester tester, {
    double startSpread = 30,
    double endSpread = 90,
  }) async {
    final center = tester.getCenter(find.byType(InteractiveViewer));
    final first = await tester.startGesture(
      center - Offset(0, startSpread),
      pointer: 1,
    );
    final second = await tester.startGesture(
      center + Offset(0, startSpread),
      pointer: 2,
    );
    for (var step = 1; step <= 6; step++) {
      final spread = startSpread + (endSpread - startSpread) * step / 6;
      await first.moveTo(center - Offset(0, spread));
      await second.moveTo(center + Offset(0, spread));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
  }

  testWidgets('预览主副标题同时过长时浮在封面上，切换短标题不移动封面', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 480);
    addTearDown(tester.view.reset);
    for (final bytes in images.take(2)) {
      final frame = (await tester.runAsync(
        () => createTestImage(width: 240, height: 320),
      ))!;
      imageCache.putIfAbsent(
        MemoryImage(bytes),
        () =>
            OneFrameImageStreamCompleter(Future.value(ImageInfo(image: frame))),
      );
    }
    final title = '超长主标题' * 40;
    final subtitle = '超长副标题' * 40;
    await tester.pumpWidget(
      buildViewer(
        titleFor: (i) => i == 0 ? title : '短标题',
        subtitleFor: (i) => i == 0 ? subtitle : '',
        actionsFor: (_) => const TorrentCoverActions(supportsCollection: true),
      ),
    );
    await tester.pumpAndSettle();
    final photo = find.byType(Image);
    const bounds = Rect.fromLTWH(60, 80, 240, 320);
    expect(tester.getRect(photo), bounds);
    expect(
      tester
          .getRect(find.byType(TorrentCoverCaption))
          .overlaps(tester.getRect(photo)),
      isTrue,
    );
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(find.textContaining('短标题'), findsOneWidget);
    expect(tester.getRect(photo), bounds);

    await tester.pumpWidget(
      MaterialApp(
        home: FullScreenImageViewer.memory(
          imageData: images.first,
          caption: TorrentCoverCaption(title: title, subtitle: subtitle),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(photo), bounds);
  });

  testWidgets('长副标题可独立滚动，切换封面同步更新标题', (tester) async {
    final subtitle = '完整副标题' * 200;
    await tester.pumpWidget(
      buildViewer(subtitleFor: (i) => i == 0 ? subtitle : '第二张'),
    );
    await tester.pumpAndSettle();
    final caption = find.text(subtitle);
    expect(tester.widget<Text>(caption).maxLines, isNull);
    final title = find.text('Title 0  (1 / 3)');
    expect(tester.widget<Text>(title).maxLines, isNull);
    final top = tester.getTopLeft(title).dy;
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title).dy, lessThan(top));
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(find.text('Title 1  (2 / 3)'), findsOneWidget);
    expect(find.text('第二张'), findsOneWidget);
    expect(caption, findsNothing);
  });

  for (final zoomIn in [true, false]) {
    testWidgets('初始状态直接双指${zoomIn ? '放大' : '缩小'}且不翻页或关闭', (tester) async {
      final changes = <int>[];
      await pumpViewerInDialog(tester, onPageChanged: changes.add);

      await pinch(
        tester,
        startSpread: zoomIn ? 30 : 90,
        endSpread: zoomIn ? 90 : 30,
      );

      expect(
        controllerFor(tester).value.getMaxScaleOnAxis(),
        zoomIn ? greaterThan(1.0) : lessThan(1.0),
      );
      expect(changes, isEmpty);
      expect(find.text('Title 0  (1 / 3)'), findsOneWidget);
      expect(find.byType(TorrentCoverGalleryViewer), findsOneWidget);
    });
  }

  testWidgets('单指先滑动再加入第二指可缩放且取消本次翻页', (tester) async {
    final changes = <int>[];
    await pumpViewerInDialog(tester, onPageChanged: changes.add);
    final center = tester.getCenter(find.byType(InteractiveViewer));
    final first = await tester.startGesture(center, pointer: 1);
    await first.moveBy(const Offset(0, -80));
    await tester.pump();
    expect(controllerFor(tester).value, Matrix4.identity());

    final second = await tester.startGesture(
      center + const Offset(0, 30),
      pointer: 2,
    );
    await first.moveBy(const Offset(0, -20));
    await second.moveBy(const Offset(0, 20));
    await tester.pump();
    await first.moveBy(const Offset(0, -20));
    await second.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(controllerFor(tester).value.getMaxScaleOnAxis(), greaterThan(1));

    await second.up();
    await first.up();
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    expect(find.byType(TorrentCoverGalleryViewer), findsOneWidget);
  });

  testWidgets('双指手势剩余单指继续移动不翻页，全部抬起后恢复翻页', (tester) async {
    final changes = <int>[];
    await pumpViewerInDialog(tester, onPageChanged: changes.add);
    final center = tester.getCenter(find.byType(InteractiveViewer));
    final first = await tester.startGesture(
      center - const Offset(0, 30),
      pointer: 1,
    );
    final second = await tester.startGesture(
      center + const Offset(0, 30),
      pointer: 2,
    );
    await first.moveBy(const Offset(0, -30));
    await second.moveBy(const Offset(0, 30));
    await tester.pump();
    await first.moveBy(const Offset(0, -20));
    await second.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(controllerFor(tester).value.getMaxScaleOnAxis(), greaterThan(1));
    await second.up();

    // 即使剩下一指时已复位，也不能把同一手势误判为翻页。
    controllerFor(tester).value = Matrix4.identity();
    await tester.pump();
    await first.moveBy(const Offset(0, -120));
    await first.up();
    await tester.pumpAndSettle();
    expect(changes, isEmpty);

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(changes, [1]);
  });

  testWidgets('围绕双击点连续放大，切换封面不会继承未完成的缩放', (tester) async {
    await pumpViewerInDialog(tester);
    final controller = controllerFor(tester);
    final viewer = find.byType(InteractiveViewer);
    final anchor = tester.getCenter(viewer) + const Offset(16, 20);
    final local = anchor - tester.getTopLeft(viewer);
    await tester.tapAt(anchor);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(anchor);
    await tester.pump();
    await tester.pump(PigeonMotion.enter ~/ 2);
    expect(controller.value.getMaxScaleOnAxis(), inExclusiveRange(1, 2));
    expect(
      (MatrixUtils.transformPoint(controller.value, local) - local).distance,
      lessThan(.01),
    );
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(controller.value, Matrix4.identity());
    expect(find.text('Title 1  (2 / 3)'), findsOneWidget);
  });

  testWidgets('双指放大后可平移，双击复位后恢复单指翻页', (tester) async {
    final changes = <int>[];
    await pumpViewerInDialog(tester, onPageChanged: changes.add);
    await pinch(tester);
    final controller = controllerFor(tester);
    final before = controller.value.getTranslation().y;

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(controller.value.getTranslation().y, isNot(before));
    expect(changes, isEmpty);

    final center = tester.getCenter(find.byType(InteractiveViewer));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(controller.value, Matrix4.identity());

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(changes, [1]);
  });

  testWidgets('双指放大后按钮切图会复位并恢复单指翻页', (tester) async {
    final changes = <int>[];
    await pumpViewerInDialog(tester, onPageChanged: changes.add);
    await pinch(tester);
    expect(controllerFor(tester).value.getMaxScaleOnAxis(), greaterThan(1));

    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(controllerFor(tester).value, Matrix4.identity());

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(changes, [1, 2]);
  });

  testWidgets('取消单指滑动不翻页，下一次滑动仍可翻页', (tester) async {
    final changes = <int>[];
    await pumpViewerInDialog(tester, onPageChanged: changes.add);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(InteractiveViewer)),
    );
    await gesture.moveBy(const Offset(0, -100));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(changes, isEmpty);

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(changes, [1]);
  });

  testWidgets('首帧复用列表封面，仅预取下一张，翻页仍正常加载', (tester) async {
    final requests = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TorrentCoverGalleryViewer(
            itemCount: () => images.length,
            initialIndex: 1,
            initialImageData: images[1],
            titleFor: (p) => 'Title $p',
            loadCover: (p) async {
              requests.add(p);
              return images[p];
            },
          ),
        ),
      ),
    );
    MemoryImage displayed() =>
        tester.widget<Image>(find.byType(Image)).image as MemoryImage;
    expect(displayed().bytes, same(images[1]));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(requests, [2]);

    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(displayed().bytes, same(images[2]));
    expect(requests, isNot(contains(1)));
  });

  testWidgets('初始加载显示第一张图与位置指示', (tester) async {
    await tester.pumpWidget(buildViewer());
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Title 0  (1 / 3)'), findsOneWidget);
    // 第一张时左侧按钮隐藏（不可后退）
    expect(find.byTooltip('上一个'), findsNothing);
    expect(find.byTooltip('下一个'), findsOneWidget);
  });

  testWidgets('点击右侧按钮翻到下一张并触发回调', (tester) async {
    var changed = -1;
    await tester.pumpWidget(buildViewer(onPageChanged: (p) => changed = p));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();

    expect(changed, 1);
    expect(find.text('Title 1  (2 / 3)'), findsOneWidget);
    expect(find.byTooltip('上一个'), findsOneWidget);
    expect(find.byTooltip('下一个'), findsOneWidget);
  });

  testWidgets('最后一张时右侧按钮隐藏', (tester) async {
    await tester.pumpWidget(buildViewer(initialIndex: 2));
    await tester.pumpAndSettle();

    expect(find.byTooltip('上一个'), findsOneWidget);
    expect(find.byTooltip('下一个'), findsNothing);
  });

  testWidgets('方向键可以翻页', (tester) async {
    var changed = -1;
    await tester.pumpWidget(buildViewer(onPageChanged: (p) => changed = p));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();

    expect(changed, 1);
  });

  testWidgets('未放大时向上滑动翻到下一张并触发回调', (tester) async {
    var changed = -1;
    await tester.pumpWidget(buildViewer(onPageChanged: (p) => changed = p));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -120));
    await tester.pumpAndSettle();

    expect(changed, 1);
    expect(find.text('Title 1  (2 / 3)'), findsOneWidget);
  });

  testWidgets('未放大时向下滑动翻回上一张', (tester) async {
    var changed = -1;
    await tester.pumpWidget(
      buildViewer(initialIndex: 1, onPageChanged: (p) => changed = p),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, 120));
    await tester.pumpAndSettle();

    expect(changed, 0);
    expect(find.text('Title 0  (1 / 3)'), findsOneWidget);
  });

  testWidgets('水平拖动不翻页', (tester) async {
    var changed = -1;
    await tester.pumpWidget(buildViewer(onPageChanged: (p) => changed = p));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(InteractiveViewer), const Offset(-200, 0));
    await tester.pumpAndSettle();

    expect(changed, -1);
    expect(find.text('Title 0  (1 / 3)'), findsOneWidget);
  });

  testWidgets('小幅垂直拖动不翻页', (tester) async {
    var changed = -1;
    await tester.pumpWidget(buildViewer(onPageChanged: (p) => changed = p));
    await tester.pumpAndSettle();

    await tester.timedDrag(
      find.byType(InteractiveViewer),
      const Offset(0, -20),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();

    expect(changed, -1);
    expect(find.text('Title 0  (1 / 3)'), findsOneWidget);
  });

  testWidgets('第一张向下滑动不翻页也不关闭查看器', (tester) async {
    var changed = -1;
    await pumpViewerInDialog(tester, onPageChanged: (p) => changed = p);

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, 120));
    await tester.pumpAndSettle();

    expect(changed, -1);
    expect(find.text('Title 0  (1 / 3)'), findsOneWidget);
    expect(find.byType(TorrentCoverGalleryViewer), findsOneWidget);
  });

  testWidgets('点击空白处仍可关闭查看器', (tester) async {
    await pumpViewerInDialog(tester);

    await tester.tapAt(const Offset(20, 300));
    await tester.pumpAndSettle();

    expect(find.byType(TorrentCoverGalleryViewer), findsNothing);
  });

  testWidgets('末尾向上滑动触发加载下一页', (tester) async {
    var count = 2;
    var loadMoreCalls = 0;
    Future<void> loadMore() async {
      loadMoreCalls++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      count = 3;
    }

    await tester.pumpWidget(
      buildViewer(
        initialIndex: 1,
        itemCount: () => count,
        hasMore: () => count < 3,
        onLoadMore: loadMore,
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -120));
    await tester.pumpAndSettle();

    expect(loadMoreCalls, 1);
    expect(find.text('Title 2  (3 / 3)'), findsOneWidget);
  });

  testWidgets('放大后拖动只平移图片，重置缩放后恢复滑动翻页', (tester) async {
    var changed = -1;
    await tester.pumpWidget(buildViewer(onPageChanged: (p) => changed = p));
    await tester.pumpAndSettle();

    final controller = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    controller.value = Matrix4.diagonal3Values(2.0, 2.0, 1.0);
    await tester.pump();

    final translationBefore = controller.value.getTranslation().y;
    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -60));
    await tester.pumpAndSettle();

    expect(changed, -1);
    expect(controller.value.getTranslation().y, isNot(translationBefore));

    controller.value = Matrix4.identity();
    await tester.pump();

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -120));
    await tester.pumpAndSettle();

    expect(changed, 1);
    expect(find.text('Title 1  (2 / 3)'), findsOneWidget);
  });

  testWidgets('加载失败时显示错误并可继续翻页', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TorrentCoverGalleryViewer(
            itemCount: () => 2,
            initialIndex: 0,
            loadCover: (p) async => p == 0 ? null : images[1],
            titleFor: (p) => 'T$p',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('图片加载失败'), findsOneWidget);
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('末尾且 hasMore 为 true 时右侧按钮可见并触发加载', (tester) async {
    var count = 2;
    var loadMoreCalls = 0;
    Future<void> loadMore() async {
      loadMoreCalls++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      count = 3;
    }

    await tester.pumpWidget(
      buildViewer(
        initialIndex: 1,
        itemCount: () => count,
        hasMore: () => count < 3,
        onLoadMore: loadMore,
      ),
    );
    await tester.pumpAndSettle();

    // 已是已知末尾，但宿主还有更多数据，右侧按钮仍显示
    expect(find.byTooltip('下一个'), findsOneWidget);

    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();

    expect(loadMoreCalls, 1);
    expect(find.text('Title 2  (3 / 3)'), findsOneWidget);
    // 没有更多数据后按钮隐藏
    expect(find.byTooltip('下一个'), findsNothing);
  });

  testWidgets('onLoadMore 完成后无新数据时停留在原位', (tester) async {
    var loadMoreCalls = 0;
    await tester.pumpWidget(
      buildViewer(
        initialIndex: 1,
        itemCount: () => 2,
        hasMore: () => loadMoreCalls == 0,
        onLoadMore: () async {
          loadMoreCalls++;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();

    expect(loadMoreCalls, 1);
    expect(find.text('Title 1  (2 / 2)'), findsOneWidget);
    expect(find.byTooltip('下一个'), findsNothing);
  });

  testWidgets('操作按钮随封面切换并整体居中', (tester) async {
    var downloaded = -1;
    await tester.pumpWidget(
      buildViewer(
        actionsFor: (position) => TorrentCoverActions(
          supportsCollection: position == 0,
          collected: position == 0,
          onCollection: () async {},
          onDownload: () async => downloaded = position,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder button(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(label == '下载' ? FilledButton : OutlinedButton),
    );
    final favorite = tester.getRect(button('取消收藏'));
    final download = tester.getRect(button('下载'));
    expect((favorite.left + download.right) / 2, closeTo(400, 0.1));
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(find.text('取消收藏'), findsNothing);
    expect(tester.getCenter(button('下载')).dx, closeTo(400, 0.1));
    await tester.tap(find.text('下载'));
    await tester.pump();
    expect(downloaded, 1);
    expect(find.byType(TorrentCoverGalleryViewer), findsOneWidget);
  });

  testWidgets('收藏操作立即更新并在失败回滚后刷新', (tester) async {
    var collected = false;
    final result = Completer<void>();
    await tester.pumpWidget(
      buildViewer(
        actionsFor: (_) => TorrentCoverActions(
          supportsCollection: true,
          collected: collected,
          onCollection: () async {
            collected = true;
            await result.future;
            collected = false;
          },
          onDownload: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('收藏'));
    await tester.pump();
    expect(find.text('取消收藏'), findsOneWidget);
    result.complete();
    await tester.pumpAndSettle();
    expect(find.text('收藏'), findsOneWidget);
  });
}
