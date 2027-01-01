import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/app_tokens.dart';
import 'package:pt_mate/widgets/pigeon.dart';
import 'package:pt_mate/widgets/pigeon_swipe_feedback.dart';
import 'package:pt_mate/widgets/torrent_list_item.dart';
import 'package:pt_mate/widgets/torrent_swipe_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late DisplaySettingsManager settings;
  late TorrentItem torrent;
  var selectionMode = false;
  var features = const SiteFeatures();
  var collectionAvailable = true;
  var downloadAvailable = true;
  var collections = 0;
  var downloads = 0;
  var taps = 0;
  var longPresses = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.resetForTest();
    settings = DisplaySettingsManager(StorageService.instance);
    await Future<void>.delayed(Duration.zero);
    addTearDown(settings.dispose);
    torrent = TorrentItem(
      id: 'swipe-test',
      name: 'Swipe test torrent',
      smallDescr: '',
      sizeBytes: 1024,
      seeders: 1,
      leechers: 0,
      createdDate: DateTime(2026),
      discountEndTime: null,
      downloadUrl: '',
      imageList: const [],
      cover: '',
      downloadStatus: DownloadStatus.none,
      discount: DiscountType.normal,
      collection: false,
      isTop: false,
      tags: const [],
    );
    selectionMode = false;
    features = const SiteFeatures();
    collectionAvailable = downloadAvailable = true;
    collections = downloads = taps = longPresses = 0;
  });

  Future<void> pumpItem(
    WidgetTester tester, {
    bool aggregate = false,
    bool selected = false,
    bool reduced = false,
    bool dark = false,
    TorrentListPresentation presentation = TorrentListPresentation.standard,
    double width = 390,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          Provider.value(value: StorageService.instance),
        ],
        child: MaterialApp(
          theme: dark ? ThemeData.dark() : null,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          home: Scaffold(
            body: ListView(
              children: [
                TorrentListItem(
                  torrent: torrent,
                  presentation: presentation,
                  isSelected: selected,
                  isSelectionMode: selectionMode,
                  isAggregateMode: aggregate,
                  siteName: aggregate ? 'Example' : null,
                  currentSite: SiteConfig(
                    id: 'example',
                    name: 'Example',
                    baseUrl: '',
                    features: features,
                  ),
                  showCoverSetting: false,
                  onToggleCollection: collectionAvailable
                      ? () {
                          collections++;
                          torrent.collection = !torrent.collection;
                        }
                      : null,
                  onDownload: downloadAvailable ? () => downloads++ : null,
                  onTap: () => taps++,
                  onLongPress: () => longPresses++,
                ),
                const SizedBox(height: 1600),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> swipe(WidgetTester tester, double distance) async {
    await tester.drag(find.byType(TorrentListItem), Offset(distance, 0));
    await tester.pumpAndSettle();
  }

  Future<TestGesture> pull(WidgetTester tester, double distance) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(TorrentListItem)),
    );
    // 第一段越过拖动识别距离，后续才是卡片跟手距离。
    await gesture.moveBy(Offset(22 * distance.sign, 0));
    await gesture.moveBy(Offset(distance, 0));
    await tester.pump();
    return gesture;
  }

  testWidgets('拖动过触发点后出现阻力，松手弹过原位时不闪出对侧下载', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    await pumpItem(tester);
    double x() => tester.getCenter(find.text(torrent.name)).dx;
    final resting = x();
    final gesture = await pull(tester, -65);
    final triggered = x();
    expect(resting - triggered, inInclusiveRange(58, 75));
    expect(find.text('收藏'), findsOneWidget);
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    expect(triggered - x(), inExclusiveRange(0, 35));
    expect(collections, 0);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(x(), greaterThan(resting));
    expect(find.text('下载'), findsNothing);
    await tester.pumpAndSettle();
    expect(x(), closeTo(resting, .01));
    expect(collections, 1);
    expect(downloads, 0);
  });

  testWidgets('跨过触发点只轻触反馈一次，松手前回拉可撤销', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    await pumpItem(tester);
    final feedback = <dynamic>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          feedback.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final gesture = await pull(tester, -95);
    await gesture.moveBy(const Offset(65, 0));
    await gesture.moveBy(const Offset(-65, 0));
    await gesture.moveBy(const Offset(65, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(feedback, ['HapticFeedbackType.selectionClick']);
    expect(collections, 0);
    expect(downloads, 0);
  });

  testWidgets('不支持收藏时左滑受阻，当前卡片轻晃提示并自动消失', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    features = const SiteFeatures(supportCollection: false);
    await pumpItem(tester, aggregate: true);
    final title = find.text(torrent.name);
    final start = tester.getCenter(title).dx;
    final gesture = await pull(tester, -140);
    expect(start - tester.getCenter(title).dx, inExclusiveRange(0, 40));
    expect(find.text('收藏'), findsNothing);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final hint = find.text('本站不支持收藏');
    expect(hint, findsOneWidget);
    final first = tester.getCenter(hint);
    expect(
      tester.getRect(find.byType(TorrentListItem)).contains(first),
      isTrue,
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getCenter(hint).dx, isNot(closeTo(first.dx, .2)));
    await tester.pump(const Duration(milliseconds: 550));
    expect(tester.getCenter(title).dx, closeTo(start, .01));
    expect(hint, findsOneWidget);
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(collections, 0);
    expect(downloads, 0);
    expect(taps, 0);
  });

  testWidgets('默认模式不支持收藏时提示不遮挡可用的下载按钮', (tester) async {
    features = const SiteFeatures(supportCollection: false);
    await pumpItem(tester, width: 320);
    final gesture = await pull(tester, -115);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final hint = find.text('本站不支持收藏');
    final download = find.text('下载').hitTestable();
    expect(hint, findsOneWidget);
    expect(find.text('收藏'), findsNothing);
    expect(
      tester.getTopRight(hint).dx,
      lessThan(tester.getTopLeft(download).dx),
    );
    await tester.tap(download);
    await tester.pump();
    expect(hint, findsNothing);
    await tester.pumpAndSettle();
    expect(downloads, 1);
    expect(collections, 0);
    expect(find.text('下载'), findsNothing);
  });

  testWidgets('切换两种滑动方式时首页标题的位置和可用宽度不变', (tester) async {
    await pumpItem(tester, presentation: TorrentListPresentation.homeCard);
    final title = find.text(torrent.name);
    final before = tester.getRect(title);
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    await tester.pumpAndSettle();
    expect(tester.getRect(title), before);
  });

  testWidgets('按钮完全展开后继续拉动时卡片有阻力，文字与图标没有拉宽', (tester) async {
    await pumpItem(tester);
    final title = find.text(torrent.name);
    final gesture = await pull(tester, -128);
    final opened = tester.getCenter(title).dx;
    double paintedWidth(Finder finder) =>
        tester.getTopRight(finder).dx - tester.getTopLeft(finder).dx;
    final icon = find.byIcon(Icons.download_outlined);
    final label = find.text('下载');
    final initialIcon = paintedWidth(icon);
    final initialLabel = paintedWidth(label);
    await gesture.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(opened - tester.getCenter(title).dx, inExclusiveRange(0, 25));
    expect(paintedWidth(icon), closeTo(initialIcon, .01));
    expect(paintedWidth(label), closeTo(initialLabel, .01));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getCenter(title).dx, greaterThan(opened));
    await tester.pumpAndSettle();
    expect(tester.getCenter(title).dx, closeTo(opened, .01));
    expect(downloads + collections, 0);
  });

  for (final mode in TorrentSwipeMode.values) {
    testWidgets('无可用按钮时左滑先显示限制图标，松手后原地提示，$mode', (tester) async {
      await settings.setTorrentSwipeMode(mode);
      features = const SiteFeatures(
        supportCollection: false,
        supportDownload: false,
      );
      await pumpItem(tester, dark: true, width: 320);
      final title = find.text(torrent.name);
      final start = tester.getCenter(title);
      final gesture = await pull(tester, -133);
      expect(find.byType(PigeonSwipeLimit), findsOneWidget);
      expect(find.byType(PigeonSwipeWarning), findsNothing);
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getCenter(title), start);
      expect(find.text('本站不支持收藏'), findsOneWidget);
      expect(find.text('下载'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(PigeonSwipeWarning), findsNothing);
      expect(collections + downloads + taps, 0);
    });

    testWidgets('轻扫、取消和纵向滚动不弹能力提示，$mode', (tester) async {
      await settings.setTorrentSwipeMode(mode);
      features = const SiteFeatures(
        supportCollection: false,
        supportDownload: false,
      );
      await pumpItem(tester);
      final short = await pull(tester, -20);
      await short.up();
      await tester.pump();
      expect(find.byType(PigeonSwipeWarning), findsNothing);
      await tester.pumpAndSettle();
      final cancelled = await pull(tester, -130);
      await cancelled.cancel();
      await tester.pump();
      expect(find.byType(PigeonSwipeWarning), findsNothing);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(TorrentListItem), const Offset(-12, -100));
      await tester.pump();
      expect(find.byType(PigeonSwipeWarning), findsNothing);
      expect(collections + downloads + taps, 0);
    });
  }

  testWidgets('减少动态效果时直接复位，受限提示静止并保留阅读时间', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    features = const SiteFeatures(supportDownload: false);
    await pumpItem(tester, reduced: true);
    final title = find.text(torrent.name);
    final rest = tester.getCenter(title);
    final gesture = await pull(tester, 120);
    await gesture.up();
    await tester.pump();
    expect(tester.getCenter(title), rest);
    final hint = find.text('本站不支持下载');
    final position = tester.getCenter(hint);
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getCenter(hint), position);
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(downloads, 0);
    await swipe(tester, -120);
    expect(collections, 1);
  });

  for (final aggregate in [false, true]) {
    testWidgets('左右滑动分别切换收藏和下载，条目保留，聚合：$aggregate', (tester) async {
      await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
      await pumpItem(tester, aggregate: aggregate);
      await swipe(tester, -150);
      expect(collections, 1);
      expect(torrent.collection, isTrue);
      expect(downloads, 0);
      expect(find.byType(TorrentListItem), findsOneWidget);
      expect(find.text('Swipe test torrent').hitTestable(), findsOneWidget);

      await pumpItem(tester, aggregate: aggregate);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(TorrentListItem)),
      );
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(const Offset(-150, 0));
      await tester.pump();
      expect(find.text('取消收藏'), findsOneWidget);
      expect(collections, 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(collections, 2);
      expect(torrent.collection, isFalse);

      await swipe(tester, 150);
      expect(downloads, 1);
      expect(collections, 2);
      expect(taps, 0);
    });
  }

  for (final width in [320.0, 390.0, 768.0]) {
    testWidgets('较短滑动可触发双向操作，轻微滑动不触发，宽度：$width', (tester) async {
      await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
      await pumpItem(tester, width: width);
      await swipe(tester, -30);
      await swipe(tester, 30);
      expect(collections, 0);
      expect(downloads, 0);

      final distance = width == 768 ? 100.0 : 80.0;
      await swipe(tester, -distance);
      expect(collections, 1);
      expect(downloads, 0);
      await swipe(tester, distance);
      expect(collections, 1);
      expect(downloads, 1);
    });
  }

  testWidgets('默认左滑只显示按钮，点击后执行', (tester) async {
    await pumpItem(tester);
    expect(find.byType(TorrentSwipeActions), findsNothing);
    await swipe(tester, 150);
    expect(downloads, 0);
    await swipe(tester, -150);
    expect(collections, 0);
    expect(downloads, 0);
    final download = find.text('下载').hitTestable();
    expect(download, findsOneWidget);
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(downloads, 1);
  });

  testWidgets('短滑、快速短滑、取消及纵向滚动不执行操作', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    await pumpItem(tester);
    await swipe(tester, -50);
    await tester.fling(find.byType(TorrentListItem), const Offset(50, 0), 1500);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(TorrentListItem)),
    );
    await gesture.moveBy(const Offset(-20, 0));
    await gesture.moveBy(const Offset(-160, 0));
    await gesture.cancel();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(TorrentListItem), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(collections, 0);
    expect(downloads, 0);
    expect(taps, 0);
    expect(
      tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
      greaterThan(0),
    );
  });

  testWidgets('选中资源卡使用金色勾和浅金底，标题位置不移动', (tester) async {
    await pumpItem(tester);
    final title = find.text(torrent.name);
    final bounds = tester.getRect(title);
    selectionMode = true;
    await pumpItem(tester, selected: true);
    expect(tester.getRect(title), bounds);
    expect(find.byType(PigeonCheck), findsOneWidget);
    final card = tester.widget<AnimatedContainer>(
      find.ancestor(of: title, matching: find.byType(AnimatedContainer)).first,
    );
    final colors = Theme.of(tester.element(title)).colorScheme;
    final decoration = card.decoration! as BoxDecoration;
    expect(
      decoration.color,
      PigeonPalette.selectedPaper(colors.surfaceContainerLow),
    );
    expect((decoration.border! as Border).top.color, PigeonPalette.gold);
    await pumpItem(tester);
    expect(find.byType(PigeonCheck), findsNothing);
  });

  for (final mode in TorrentSwipeMode.values) {
    testWidgets('在标题文字上长按同样进入多选，$mode', (tester) async {
      await settings.setTorrentSwipeMode(mode);
      await pumpItem(tester);
      await tester.longPress(find.text(torrent.name));
      await tester.pumpAndSettle();
      expect(longPresses, 1);
      expect(taps, 0);
      expect(find.text(torrent.name), findsOneWidget);
    });
  }

  testWidgets('鼠标悬停标题仍显示完整文本', (tester) async {
    await pumpItem(tester, width: 1024);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.text(torrent.name)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(torrent.name, findRichText: true), findsNWidgets(2));
    expect(longPresses, 0);
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('多选禁用双向操作，点击与长按仍可用', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    selectionMode = true;
    await pumpItem(tester);
    await swipe(tester, -150);
    await swipe(tester, 150);
    expect(collections, 0);
    expect(downloads, 0);
    await tester.tap(find.byType(TorrentListItem));
    await tester.longPress(find.byType(TorrentListItem));
    expect(taps, 1);
    expect(longPresses, 1);
  });

  testWidgets('不支持的方向不可触发，另一方向正常', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    features = const SiteFeatures(supportCollection: false);
    await pumpItem(tester);
    await swipe(tester, -150);
    await swipe(tester, 150);
    expect(collections, 0);
    expect(downloads, 1);
    features = const SiteFeatures(supportDownload: false);
    await pumpItem(tester);
    await swipe(tester, -150);
    await swipe(tester, 150);
    expect(collections, 1);
    expect(downloads, 1);
  });

  testWidgets('回调为空时不可操作', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    collectionAvailable = downloadAvailable = false;
    await pumpItem(tester);
    final gesture = await pull(tester, -150);
    await gesture.up();
    await tester.pump();
    expect(find.byType(PigeonSwipeWarning), findsNothing);
    await tester.pumpAndSettle();
    await swipe(tester, 150);
    expect(collections, 0);
    expect(downloads, 0);
  });

  testWidgets('切换模式或进入多选时取消进行中的操作', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    await pumpItem(tester);
    var gesture = await tester.startGesture(
      tester.getCenter(find.byType(TorrentListItem)),
    );
    await gesture.moveBy(const Offset(20, 0));
    await gesture.moveBy(const Offset(160, 0));
    await settings.setTorrentSwipeMode(TorrentSwipeMode.revealButtons);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(downloads, 0);

    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    await tester.pumpAndSettle();
    gesture = await tester.startGesture(
      tester.getCenter(find.byType(TorrentListItem)),
    );
    await gesture.moveBy(const Offset(-20, 0));
    await gesture.moveBy(const Offset(-160, 0));
    selectionMode = true;
    await pumpItem(tester);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(collections, 0);
  });

  testWidgets('回弹过程中再次滑动不重复执行，复位后可再操作', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    await pumpItem(tester);
    await tester.drag(find.byType(TorrentListItem), const Offset(150, 0));
    await tester.pump(const Duration(milliseconds: 30));
    await tester.drag(find.byType(TorrentListItem), const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(downloads, 1);
    await swipe(tester, 150);
    expect(downloads, 2);
  });

  testWidgets('大屏保持现有按钮交互', (tester) async {
    await settings.setTorrentSwipeMode(TorrentSwipeMode.swipeActions);
    await pumpItem(tester, width: 1024);
    expect(find.byType(TorrentSwipeActions), findsNothing);
    await swipe(tester, -180);
    await swipe(tester, 180);
    expect(collections, 0);
    expect(downloads, 0);
    expect(find.byTooltip('下载'), findsOneWidget);
  });
}
