import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../storage/storage_service.dart';
import 'app_tokens.dart';
import 'pigeon_fields.dart';

enum PigeonTheme {
  sunny('晴空'),
  blue('蓝天'),
  moon('月夜');

  const PigeonTheme(this.label);
  final String label;
}

class ThemeManager extends ChangeNotifier {
  final StorageService _storageService;
  bool _disposed = false;

  PigeonTheme _selection = PigeonTheme.sunny;
  PigeonTheme get selection => _selection;
  bool _followSystemDark = true;
  bool get followSystemDark => _followSystemDark;

  ThemeManager(this._storageService) {
    _loadThemeSettings();
  }

  // 系统只覆盖当前外观，不改变预览卡上的选择。
  ThemeMode get flutterThemeMode {
    if (_selection == PigeonTheme.moon) return ThemeMode.dark;
    return _followSystemDark ? ThemeMode.system : ThemeMode.light;
  }

  Future<void> select(PigeonTheme value) async {
    if (_selection == value) return;
    _selection = value;
    notifyListeners();
    await _storageService.saveThemeMode(value.name);
  }

  Future<void> setFollowSystemDark(bool value) async {
    if (_followSystemDark == value) return;
    _followSystemDark = value;
    notifyListeners();
    await _storageService.saveFollowSystemDark(value);
  }

  Future<void> _loadThemeSettings() async {
    try {
      final name = await _storageService.loadThemeMode();
      final followSystemDark = await _storageService.loadFollowSystemDark();
      _selection = PigeonTheme.values.firstWhere(
        (theme) => theme.name == name,
        orElse: () => PigeonTheme.sunny,
      );
      _followSystemDark = followSystemDark;
    } catch (e) {
      if (kDebugMode) Logger().e('加载主题设置失败: $e');
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  // 获取字体fallback配置
  List<String>? _getFontFallback() {
    switch (Platform.operatingSystem) {
      case 'windows':
        return [
          'Microsoft YaHei UI',
          'Microsoft YaHei',
          'SimHei',
          'SimSun',
          'Arial Unicode MS',
          'sans-serif',
        ];
      case 'linux':
        return [
          'WenQuanYi Zen Hei',
          'Noto Sans CJK SC',
          'Source Han Sans SC',
          'DejaVu Sans',
          'Liberation Sans',
          'sans-serif',
        ];
      case 'macos':
        return [
          'PingFang SC',
          'Hiragino Sans GB',
          'STHeiti',
          'Arial Unicode MS',
          'Helvetica Neue',
          'sans-serif',
        ];
      default:
        // 安卓、iOS使用系统默认字体
        return null;
    }
  }

  ThemeData get lightTheme => _buildTheme(
    ColorScheme.fromSeed(seedColor: PigeonPalette.ink),
    AppSemanticColors.light,
  );

  ThemeData get darkTheme => _buildTheme(
    ColorScheme.fromSeed(
      seedColor: PigeonPalette.ink,
      brightness: Brightness.dark,
    ),
    AppSemanticColors.dark,
  );

  ThemeData _buildTheme(ColorScheme colorScheme, AppSemanticColors semantic) {
    final fontFallback = _getFontFallback();
    final isDark = colorScheme.brightness == Brightness.dark;
    final blue = !isDark && _selection == PigeonTheme.blue;
    final background = isDark
        ? const Color(0xff0d1230)
        : blue
        ? const Color(0xffeaf7ff)
        : const Color(0xfffff6e9);
    final paper = isDark
        ? const Color(0xff1c2452)
        : blue
        ? Colors.white
        : const Color(0xfffffcf8);
    final ink = isDark ? const Color(0xfffff8ee) : PigeonPalette.ink;
    final shadow = isDark
        ? Colors.transparent
        : blue
        ? const Color(0x66326088)
        : const Color(0x80995818);
    colorScheme = colorScheme.copyWith(
      surface: background,
      onSurface: ink,
      onSurfaceVariant: isDark
          ? const Color(0xffbbc4e2)
          : blue
          ? const Color(0xff536579)
          : const Color(0xff606572),
      surfaceContainerLowest: paper,
      surfaceContainerLow: paper,
      surfaceContainer: Color.lerp(paper, background, .5),
      surfaceContainerHigh: Color.lerp(paper, ink, .06),
      surfaceContainerHighest: Color.lerp(paper, ink, .10),
      outlineVariant: ink.withValues(alpha: .18),
    );
    const label = TextStyle(fontWeight: FontWeight.w700, fontSize: 15);
    final menuShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: colorScheme.outlineVariant),
    );
    return ThemeData(
      popupMenuTheme: PopupMenuThemeData(
        color: paper,
        surfaceTintColor: Colors.transparent,
        shadowColor: shadow,
        shape: menuShape,
        elevation: 6,
        position: PopupMenuPosition.under,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(paper),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: WidgetStatePropertyAll(shadow),
          elevation: const WidgetStatePropertyAll(6),
          shape: WidgetStatePropertyAll(menuShape),
        ),
      ),
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      fontFamilyFallback: fontFallback,
      extensions: [
        blue
            ? semantic.copyWith(
                seeders: const Color(0xff167937),
                leechers: const Color(0xffb94b00),
              )
            : semantic,
        PigeonPalette(blue: blue),
      ],
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          foregroundColor: PigeonPalette.ink,
          backgroundColor: PigeonPalette.orange,
          backgroundBuilder: (context, states, child) => DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              gradient:
                  states.contains(WidgetState.disabled) ||
                      states.contains(WidgetState.pressed)
                  ? null
                  : const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x66ffffff),
                        Color(0x00ffffff),
                        Color(0x15a33600),
                      ],
                    ),
            ),
            child: child,
          ),
          elevation: 3,
          shadowColor: shadow,
          textStyle: label,
          minimumSize: const Size(56, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          backgroundColor: paper,
          elevation: 2,
          shadowColor: shadow,
          side: BorderSide(
            color: Colors.white.withValues(alpha: isDark ? .18 : .75),
          ),
          minimumSize: const Size(56, 44),
          textStyle: label,
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? PigeonPalette.gold
              : null,
        ),
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? Colors.white
              : null,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 2,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: ink),
        actionsIconTheme: IconThemeData(color: ink),
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w500,
          color: ink,
          fontFamilyFallback: fontFallback,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: isDark ? 0 : 3,
        shadowColor: shadow,
        surfaceTintColor: Colors.transparent,
        color: colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(
            color: Colors.white.withValues(alpha: isDark ? .18 : .8),
          ),
        ),
        margin: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        labelStyle: TextStyle(
          fontSize: AppFontSize.caption,
          color: colorScheme.onSurfaceVariant,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 2,
        ),
      ),
      inputDecorationTheme: PigeonFields.theme(colorScheme),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: isDark ? PigeonPalette.gold : PigeonPalette.ink,
        selectionColor: PigeonPalette.gold.withValues(alpha: .35),
      ),
      dividerTheme: DividerThemeData(
        color: ink.withValues(alpha: isDark ? .18 : .10),
        space: 1,
        thickness: 1,
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    );
  }
}
