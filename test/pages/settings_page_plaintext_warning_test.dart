import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/pages/settings_page.dart';
import 'package:pt_mate/services/network/network_timeout_settings.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/android_secure_storage_profile_resolver.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/theme_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FailingSiteTagStorage implements StorageService {
  @override
  Future<bool> loadAutoAddSiteTag() async => false;

  @override
  Future<bool> loadAutoLoadImages() =>
      StorageService.instance.loadAutoLoadImages();

  @override
  Future<void> saveAutoAddSiteTag(bool enabled) async {
    throw StateError('test preference write failure');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingSwipeModeStorage extends _FailingVisibleTagStorage {
  @override
  Future<TorrentSwipeMode> loadTorrentSwipeMode() =>
      StorageService.instance.loadTorrentSwipeMode();

  @override
  Future<void> saveTorrentSwipeMode(TorrentSwipeMode mode) async {
    throw StateError('test preference write failure');
  }
}

class _FailingVisibleTagStorage implements StorageService {
  @override
  Future<bool> loadShowCoverImages() =>
      StorageService.instance.loadShowCoverImages();

  @override
  Future<void> loadVisibleTags() => StorageService.instance.loadVisibleTags();

  @override
  List<String> get visibleTags => StorageService.instance.visibleTags;

  @override
  Future<void> saveVisibleTags(List<String> tags) async {
    throw StateError('test preference write failure');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const profileChannel = MethodChannel('pt_mate/secure_storage_profile');
  final storage = StorageService.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage.resetForTest();
    storage.overridePlatformForTest(TargetPlatform.android);
    storage.overrideAndroidSecureStorageProfileForTest(
      AndroidSecureStorageProfile.plaintext,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(profileChannel, (_) async => null);
    await storage.initializeSecureStorage();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(profileChannel, null);
    storage.resetForTest();
  });

  Future<void> pumpSettings(
    WidgetTester tester, {
    bool settle = true,
    StorageService? settingsStorage,
    StorageService? displayStorage,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeManager>(
            create: (_) => ThemeManager(storage),
          ),
          ChangeNotifierProvider<DisplaySettingsManager>(
            create: (_) => DisplaySettingsManager(displayStorage ?? storage),
          ),
          Provider<StorageService>.value(value: settingsStorage ?? storage),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets('图片和日志开关首帧禁用，读取完成后原位启用', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 3000);
    addTearDown(tester.view.reset);
    await pumpSettings(tester, settle: false);
    final tiles = [
      for (final title in ['详情页图片', '封面图片', '记录日志到本地文件'])
        find.widgetWithText(SwitchListTile, title),
    ];
    final sizes = tiles.map(tester.getSize).toList();
    for (final tile in tiles) {
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
    }
    await tester.pumpAndSettle();
    for (final tile in tiles) {
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNotNull);
    }
    expect(tiles.map(tester.getSize), sizes);
  });

  testWidgets('小屏外观提供三个预览，跟随开关独立保存', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);
    await pumpSettings(tester);
    for (final name in ['晴空', '蓝天', '月夜']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('动态取色'), findsNothing);
    expect(find.text('自定义主题色'), findsNothing);
    final follow = find.widgetWithText(SwitchListTile, '跟随系统深色模式');
    expect(tester.widget<SwitchListTile>(follow).value, isTrue);
    await tester.tap(find.text('蓝天'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(follow);
    await tester.tap(follow);
    await tester.pumpAndSettle();
    expect(await storage.loadThemeMode(), 'blue');
    expect(await storage.loadFollowSystemDark(), isFalse);
    expect(tester.takeException(), isNull);
  });

  Finder siteTagSwitch() => find.widgetWithText(SwitchListTile, '自动添加站点标签');

  Future<void> selectSwipeMode(WidgetTester tester, String label) async {
    final tile = find.widgetWithText(ListTile, '种子滑动操作');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.descendant(
        of: find.byType(ListView).last,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SimpleDialogOption, label));
    await tester.pumpAndSettle();
  }

  testWidgets('滑动方式默认显示按钮，保存后重建仍保留且可切回', (tester) async {
    await pumpSettings(tester);
    await selectSwipeMode(tester, '左滑收藏，右滑下载');
    expect(await storage.loadTorrentSwipeMode(), TorrentSwipeMode.swipeActions);
    expect(
      tester
          .element(find.byType(SettingsPage))
          .read<DisplaySettingsManager>()
          .torrentSwipeMode,
      TorrentSwipeMode.swipeActions,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSettings(tester);
    await selectSwipeMode(tester, '左滑显示按钮');
    expect(
      await storage.loadTorrentSwipeMode(),
      TorrentSwipeMode.revealButtons,
    );
  });

  testWidgets('滑动方式保存失败时保留原值并提示错误', (tester) async {
    await pumpSettings(tester, displayStorage: _FailingSwipeModeStorage());
    await selectSwipeMode(tester, '左滑收藏，右滑下载');
    expect(
      await storage.loadTorrentSwipeMode(),
      TorrentSwipeMode.revealButtons,
    );
    expect(find.text('左滑显示按钮'), findsOneWidget);
    expect(find.textContaining('保存种子列表滑动方式失败'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  Future<Finder> expandVisibleTags(WidgetTester tester) async {
    final title = find.text('过滤标签');
    await tester.scrollUntilVisible(
      title,
      300,
      scrollable: find.descendant(
        of: find.byType(ListView).last,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(title);
    await tester.pumpAndSettle();
    final chip = find.widgetWithText(FilterChip, '4K');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    return chip;
  }

  testWidgets('标签展示设置保存后更新共享状态，重建设置页仍保留', (tester) async {
    await pumpSettings(tester);
    final chip = await expandVisibleTags(tester);
    expect(tester.widget<FilterChip>(chip).selected, isTrue);

    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(tester.widget<FilterChip>(chip).selected, isFalse);
    final settings = tester
        .element(find.byType(SettingsPage))
        .read<DisplaySettingsManager>();
    expect(settings.visibleTags, isNot(contains(TagType.fourK.name)));
    expect(storage.visibleTags, isNot(contains(TagType.fourK.name)));
    expect(find.text('过滤标签'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSettings(tester);
    final restoredChip = await expandVisibleTags(tester);
    expect(tester.widget<FilterChip>(restoredChip).selected, isFalse);
  });

  testWidgets('标签展示设置保存失败时保留选中状态并提示错误', (tester) async {
    await pumpSettings(tester, displayStorage: _FailingVisibleTagStorage());
    final chip = await expandVisibleTags(tester);
    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(tester.widget<FilterChip>(chip).selected, isTrue);
    expect(tester.widget<FilterChip>(chip).onSelected, isNotNull);
    expect(storage.visibleTags, contains(TagType.fourK.name));
    expect(find.textContaining('保存标签展示设置失败'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('自动站点标签总开关默认关闭，保存后重建设置页仍开启', (tester) async {
    await pumpSettings(tester);
    await tester.ensureVisible(siteTagSwitch());
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(siteTagSwitch()).value, isFalse);
    await tester.tap(siteTagSwitch());
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(siteTagSwitch()).value, isTrue);
    expect(await storage.loadAutoAddSiteTag(), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSettings(tester);
    await tester.ensureVisible(siteTagSwitch());
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(siteTagSwitch()).value, isTrue);
  });

  testWidgets('自动站点标签保存失败时保持开关原值并显示错误', (tester) async {
    await pumpSettings(tester, settingsStorage: _FailingSiteTagStorage());
    await tester.ensureVisible(siteTagSwitch());
    await tester.pumpAndSettle();
    await tester.tap(siteTagSwitch());
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(siteTagSwitch()).value, isFalse);
    expect(find.textContaining('保存自动站点标签设置失败'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('设置页持续显示 Android 明文凭据存储警告', (tester) async {
    await pumpSettings(tester);

    expect(find.text('Android 明文凭据存储'), findsOneWidget);
    expect(find.textContaining('Cookie、API Key 和密码正以明文'), findsOneWidget);
  });

  testWidgets('网络超时显示默认值并校验、保存两项设置', (tester) async {
    final settings = NetworkTimeoutSettings.instance;
    await settings.load();
    addTearDown(() async {
      SharedPreferences.setMockInitialValues({});
      await settings.load();
    });
    await pumpSettings(tester);

    final tile = find.widgetWithText(ListTile, '网络超时');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.descendant(
        of: find.byType(ListView).last,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('连接 15 秒 · 读取 60 秒'), findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();

    final connect = find.widgetWithText(TextFormField, '连接超时');
    final receive = find.widgetWithText(TextFormField, '读取超时');
    final save = find.widgetWithText(FilledButton, '保存');
    await tester.enterText(connect, '0');
    await tester.enterText(receive, '301');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('请输入 1–300 之间的整数'), findsNWidgets(2));
    expect(settings.connectSeconds, 15);
    expect(settings.receiveSeconds, 60);

    await tester.enterText(connect, '25');
    await tester.enterText(receive, '120');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('连接 25 秒 · 读取 120 秒'), findsOneWidget);
  });
}
