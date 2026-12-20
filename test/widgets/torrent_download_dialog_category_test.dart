import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/downloader/downloader_config.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/widgets/torrent_download_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => StorageService.instance.resetForTest());

  testWidgets('QB category menu scrolls to the last category on a phone', (
    tester,
  ) async {
    final categories = List.generate(36, (index) => '分类 $index');
    await _showDownloadDialog(tester, categories);

    await tester.tap(find.byKey(const ValueKey('download-category')));
    await tester.pumpAndSettle();

    final menu = find
        .ancestor(
          of: find.byKey(const ValueKey('pigeon-menu-item-0')),
          matching: find.byType(SingleChildScrollView),
        )
        .first;
    expect(menu, findsOneWidget);
    expect(tester.getSize(menu).height, lessThanOrEqualTo(320));

    final scrollable = find.descendant(
      of: menu,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));

    await tester.drag(menu, const Offset(0, -1400));
    await tester.pumpAndSettle();
    await tester.drag(menu, const Offset(0, -700));
    await tester.pumpAndSettle();

    expect(position.pixels, greaterThan(0));
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
    await tester.tap(find.text('分类 35').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pigeon-menu-item-0')), findsNothing);
    expect(find.text('分类 35'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short QB category menu also allows clearing the selection', (
    tester,
  ) async {
    await _showDownloadDialog(tester, ['分类 0', '分类 1']);

    final field = find.byKey(const ValueKey('download-category'));
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(
      tester
          .state<ScrollableState>(
            find.descendant(
              of: find
                  .ancestor(
                    of: find.byKey(const ValueKey('pigeon-menu-item-0')),
                    matching: find.byType(SingleChildScrollView),
                  )
                  .first,
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .maxScrollExtent,
      0,
    );

    await tester.tap(find.text('分类 1').last);
    await tester.pumpAndSettle();
    expect(find.text('分类 1'), findsOneWidget);

    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('不使用分类').last);
    await tester.pumpAndSettle();

    expect(
      tester
          .state<FormFieldState<String?>>(
            find.descendant(
              of: field,
              matching: find.byType(FormField<String?>),
            ),
          )
          .value,
      isNull,
    );
    expect(find.text('不使用分类'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final size in [const Size(393, 852), const Size(1280, 720)]) {
    testWidgets('分类菜单与输入框等宽并按屏幕展开 $size', (tester) async {
      await _showDownloadDialog(
        tester,
        ['电影', '电视剧', '国漫', '纪录片', '动漫', '综艺'],
        size: size,
        paths: const {'国漫': '/downloads/国漫'},
        tags: const ['PT', '动画', '电影'],
        dialog: const TorrentDownloadDialog(
          torrentName:
              'Zhong Guo Shen Hua Gu Shi S01 2021 1080p WEB-DL H.264 AAC-CSWEB',
        ),
      );
      final field = find.byKey(const ValueKey('download-category'));
      await tester.tap(field);
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('pigeon-menu-item-0'));
      final rect = tester.getRect(field);
      final item = tester.getRect(first);
      expect(item.width, closeTo(rect.width - 12, 2));
      if (size.width > 768) {
        expect(item.top, lessThan(rect.top));
      } else {
        expect(item.top, greaterThan(rect.bottom));
      }
      await tester.tap(find.text('国漫'));
      await tester.pumpAndSettle();
      expect(find.text('跟随分类'), findsOneWidget);
      expect(find.text('/downloads/国漫'), findsOneWidget);
      await tester.tap(find.byTooltip('选择已有路径'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('/downloads'));
      await tester.pumpAndSettle();
      expect(find.text('跟随分类'), findsNothing);
      if (size.width < 768) {
        await tester.tap(find.textContaining('全部 3'));
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField).last, '动画');
      await tester.pumpAndSettle();
      expect(find.text('PT'), findsNothing);
      await tester.tap(find.byType(FilterChip).first);
      await tester.pumpAndSettle();
      expect(find.text('已选 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('小屏批量下载和本地保存模式切换保留选项', (tester) async {
    await _showDownloadDialog(
      tester,
      ['电影'],
      size: const Size(320, 640),
      dialog: const TorrentDownloadDialog(
        itemCount: 8,
        isGazelleSite: true,
        includesPigGo: true,
      ),
    );
    expect(find.text('使用 FL Token'), findsOneWidget);
    await tester.tap(find.text('下载到本地'));
    await tester.pumpAndSettle();
    expect(find.text('批量保存到本地'), findsOneWidget);
    expect(find.text('分类'), findsNothing);
    await tester.tap(find.text('发送到下载器'));
    await tester.pumpAndSettle();
    expect(find.text('开始批量下载'), findsOneWidget);
    expect(find.text('使用 FL Token'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _showDownloadDialog(
  WidgetTester tester,
  List<String> categories, {
  Size size = const Size(393, 852),
  List<String> tags = const ['标签'],
  Map<String, String> paths = const {},
  TorrentDownloadDialog dialog = const TorrentDownloadDialog(),
}) async {
  const config = QbittorrentConfig(
    id: 'qb-test',
    name: 'Test QB',
    host: '127.0.0.1',
    port: 8080,
    username: 'admin',
    password: 'password',
  );
  SharedPreferences.setMockInitialValues({
    StorageKeys.downloaderConfigs: jsonEncode([config.toJson()]),
    StorageKeys.defaultDownloaderId: config.id,
    StorageKeys.downloaderCategoriesKey(config.id): categories,
    StorageKeys.downloaderTagsKey(config.id): tags,
    StorageKeys.downloaderCategoryPathsKey(config.id): jsonEncode(paths),
    StorageKeys.downloaderPathsKey(config.id): ['/downloads'],
  });

  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => dialog.show(context),
            child: const Text('打开下载设置'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开下载设置'));
  await tester.pumpAndSettle();
}
