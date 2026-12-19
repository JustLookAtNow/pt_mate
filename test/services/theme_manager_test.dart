import 'dart:typed_data';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/theme_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('浅色天空选择持久化，月夜保持深色', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService.instance;
    storage.resetForTest();
    addTearDown(storage.resetForTest);
    final manager = ThemeManager(storage);
    addTearDown(manager.dispose);
    await tester.pumpAndSettle();
    expect(manager.lightTheme.scaffoldBackgroundColor, const Color(0xfffff6e9));
    await manager.setBlueSky(true);
    expect(manager.lightTheme.scaffoldBackgroundColor, const Color(0xffeaf7ff));
    expect(manager.darkTheme.scaffoldBackgroundColor, const Color(0xff0d1230));
    final restored = ThemeManager(storage);
    addTearDown(restored.dispose);
    await tester.pumpAndSettle();
    expect(restored.blueSky, isTrue);
  });

  testWidgets('uses the device palette for both Material themes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const deviceColor = Color(0xff217847);
    // Android sends five palettes with thirteen ARGB tones each.
    final palette = Int32List.fromList(
      List.filled(5 * 13, deviceColor.toARGB32()),
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, (
      call,
    ) async {
      expect(call.method, DynamicColorPlugin.methodName);
      return palette;
    });
    addTearDown(
      () =>
          messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, null),
    );

    final manager = ThemeManager(StorageService.instance);
    addTearDown(manager.dispose);
    await manager.initializeDynamicColor();
    await tester.pump();

    expect(manager.lightTheme.colorScheme.primary, deviceColor);
    expect(manager.darkTheme.colorScheme.primary, deviceColor);
    expect(manager.darkTheme.colorScheme.brightness, Brightness.dark);

    await manager.setUseDynamicColor(false);
    expect(manager.lightTheme.colorScheme.primary, isNot(deviceColor));
    expect(manager.darkTheme.colorScheme.primary, isNot(deviceColor));
  });
}
