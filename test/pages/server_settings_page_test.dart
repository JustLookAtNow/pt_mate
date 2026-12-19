import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/pages/server_settings_page.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  final storage = StorageService.instance;
  late Map<String, String> secureValues;

  setUp(() async {
    final sites = List.generate(
      12,
      (index) => SiteConfig(
        id: 'site-${index + 1}',
        name: '站点 ${index + 1}',
        baseUrl: 'https://site-${index + 1}.example',
        siteColor: Colors.blue.toARGB32(),
      ),
    );
    SharedPreferences.setMockInitialValues({
      StorageKeys.siteConfigs: jsonEncode(
        sites.map((site) => site.toJson()).toList(),
      ),
      StorageKeys.activeSiteId: sites.first.id,
      StorageKeys.healthStatuses: jsonEncode({
        sites.first.id: HealthStatus(
          ok: true,
          updatedAt: DateTime.now().subtract(const Duration(minutes: 2)),
        ).toJson(),
      }),
      StorageKeys.lastSiteHealthRefreshCheck:
          DateTime.now().millisecondsSinceEpoch,
    });
    storage.resetForTest();
    storage.overridePlatformForTest(TargetPlatform.iOS);
    secureValues = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
          final arguments = call.arguments as Map<dynamic, dynamic>?;
          final key = arguments?['key'] as String?;
          switch (call.method) {
            case 'write':
              secureValues[key!] = arguments!['value'] as String;
              return null;
            case 'read':
              return secureValues[key];
            case 'delete':
              secureValues.remove(key);
              return null;
            case 'readAll':
              return Map<String, String>.from(secureValues);
            default:
              return null;
          }
        });
    await storage.initializeSecureStorage();
    expect(await storage.loadSiteConfigs(), hasLength(12));
  });

  tearDown(() async {
    await storage.waitForPendingSecureStorageCleanup();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
    storage.resetForTest();
  });

  testWidgets('手机顶部操作固定，最后访问与刷新时间分开显示', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: ServerSettingsPage()));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    for (var attempt = 0; attempt < 50; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('站点 1').evaluate().isNotEmpty) {
        break;
      }
    }
    expect(find.text('站点 1'), findsOneWidget);

    expect(find.text('当前'), findsOneWidget);
    expect(find.text('最后访问 —'), findsWidgets);
    expect(find.text('2 分钟前刷新'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -5000));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('站点 12'), findsOneWidget);

    final lastCard = find.ancestor(
      of: find.text('站点 12'),
      matching: find.byType(Card),
    );
    final addSite = find.byKey(const ValueKey('add-site-button'));

    expect(lastCard, findsOneWidget);
    expect(addSite, findsOneWidget);
    expect(
      tester.getTopLeft(lastCard).dy,
      greaterThan(tester.getBottomLeft(addSite).dy),
    );
  });

  testWidgets('桌面配置使用对齐的表头与顶部操作栏', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: ServerSettingsPage()));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    for (var attempt = 0; attempt < 50; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('站点 1').evaluate().isNotEmpty) break;
    }

    final firstSite = find.text('站点 1');
    final heading = find.text('站点信息');
    final addSite = find.byKey(const ValueKey('add-site-button'));
    expect(firstSite, findsOneWidget);
    expect(heading, findsOneWidget);
    expect(find.text('最后访问'), findsOneWidget);
    expect(find.text('更新'), findsOneWidget);
    expect(find.text('2 分钟前'), findsOneWidget);
    expect(
      tester.getTopLeft(heading).dx,
      closeTo(tester.getTopLeft(firstSite).dx, 1),
    );
    expect(
      tester.getBottomLeft(addSite).dy,
      lessThan(tester.getTopLeft(heading).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面向下排序后保存正确位置', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: ServerSettingsPage()));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('排序'));
    await tester.pumpAndSettle();
    final handles = find.byIcon(Icons.drag_handle);
    final start = tester.getCenter(handles.first);
    final end = tester.getCenter(handles.at(2)) - const Offset(0, 12);
    final drag = await tester.startGesture(start);
    await tester.pump();
    await drag.moveTo(Offset.lerp(start, end, 0.4)!);
    await tester.pump(const Duration(milliseconds: 300));
    await drag.moveTo(end);
    await tester.pump(const Duration(milliseconds: 400));
    await drag.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    final saved = await tester.runAsync(() => storage.loadSiteConfigs());
    expect(saved!.take(3).map((site) => site.id), [
      'site-2',
      'site-3',
      'site-1',
    ]);
  });
  testWidgets('添加自定义站点后宽屏分栏，密钥默认隐藏且可切换', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: SiteEditPage()));
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('基本信息')).dx,
      lessThan(tester.getTopLeft(find.text('功能配置')).dx),
    );
    expect(find.widgetWithText(FilledButton, '添加站点'), findsOneWidget);
    expect(find.byTooltip('测试连接'), findsOneWidget);
    expect(
      tester
          .widgetList<TextField>(find.byType(TextField))
          .any((field) => field.obscureText),
      isTrue,
    );
    await tester.tap(find.byTooltip('显示密钥'));
    await tester.pump();
    expect(
      tester
          .widgetList<TextField>(find.byType(TextField))
          .any((field) => field.obscureText),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机编辑回填原配置，滚动时保留底部操作', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final site = SiteConfig(
      id: 'custom',
      name: '我的站点',
      baseUrl: 'https://custom.example/',
      apiKey: 'test-key',
      siteColor: 0xff1689ff,
    );
    await tester.pumpWidget(MaterialApp(home: SiteEditPage(site: site)));
    await tester.pumpAndSettle();
    expect(find.text('我的站点'), findsOneWidget);
    expect(find.text('https://custom.example/'), findsOneWidget);
    expect(find.byTooltip('显示密钥'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsWidgets);
    final save = find.text('保存');
    final top = tester.getTopLeft(save);
    expect(
      tester.getTopLeft(find.text('功能配置')).dy,
      greaterThan(tester.getTopLeft(find.text('基本信息')).dy),
    );
    await tester.drag(find.text('基本信息'), const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(save), top);
    expect(tester.takeException(), isNull);
  });
}
