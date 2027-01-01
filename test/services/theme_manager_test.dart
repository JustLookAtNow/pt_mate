import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/app_tokens.dart';
import 'package:pt_mate/services/theme/theme_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final storage = StorageService.instance;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    storage.resetForTest();
  });
  tearDown(storage.resetForTest);

  testWidgets('月夜卡片、弹窗和底部面板共用蓝紫描边', (tester) async {
    final manager = ThemeManager(storage);
    addTearDown(manager.dispose);
    await tester.pumpAndSettle();
    final theme = manager.darkTheme;
    for (final shape in [
      theme.dialogTheme.shape,
      theme.bottomSheetTheme.shape,
      theme.cardTheme.shape,
      theme.popupMenuTheme.shape,
    ]) {
      expect(
        (shape! as RoundedRectangleBorder).side,
        const BorderSide(color: PigeonPalette.nightEdge),
      );
    }
  });

  testWidgets('默认晴空，切换系统深色时保留蓝天选择，恢复浅色后自动还原', (tester) async {
    final platform = tester.binding.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.light;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    final manager = ThemeManager(storage);
    addTearDown(manager.dispose);
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: manager,
        builder: (_, _) => MaterialApp(
          theme: manager.lightTheme,
          darkTheme: manager.darkTheme,
          themeMode: manager.flutterThemeMode,
          home: const Scaffold(),
        ),
      ),
    );
    Color color() =>
        Theme.of(tester.element(find.byType(Scaffold))).scaffoldBackgroundColor;
    await tester.pumpAndSettle();
    expect(manager.followSystemDark, isTrue);
    expect(color(), const Color(0xfffff6e9));
    await manager.select(PigeonTheme.blue);
    await tester.pumpAndSettle();
    expect(color(), const Color(0xffeaf7ff));
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(color(), const Color(0xff0d1230));
    expect(manager.selection, PigeonTheme.blue);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(color(), const Color(0xffeaf7ff));
    await manager.select(PigeonTheme.moon);
    await tester.pumpAndSettle();
    expect(color(), const Color(0xff0d1230));
  });

  testWidgets('关闭跟随后使用指定主题，重建后保留两个选项', (tester) async {
    final manager = ThemeManager(storage);
    addTearDown(manager.dispose);
    await tester.pumpAndSettle();
    await manager.setFollowSystemDark(false);
    await manager.select(PigeonTheme.blue);
    final restored = ThemeManager(storage);
    addTearDown(restored.dispose);
    await tester.pumpAndSettle();
    expect(restored.selection, PigeonTheme.blue);
    expect(restored.followSystemDark, isFalse);
    expect(restored.flutterThemeMode, ThemeMode.light);
    await restored.select(PigeonTheme.moon);
    expect(restored.flutterThemeMode, ThemeMode.dark);
  });
}
