import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:dynamic_color/dynamic_color.dart';

import '../storage/storage_service.dart';
import 'app_tokens.dart';
import 'pigeon_fields.dart';

enum AppThemeMode { system, light, dark }

class ThemeManager extends ChangeNotifier {
  final StorageService _storageService;

  AppThemeMode _themeMode = AppThemeMode.system;
  bool _useDynamicColor = true;
  Color _seedColor = PigeonPalette.ink;
  bool _blueSky = false;
  bool get blueSky => _blueSky;

  Future<void> setBlueSky(bool value) async {
    if (value == _blueSky) return;
    _blueSky = value;
    notifyListeners();
    await _storageService.saveBlueSky(value);
  }

  ColorScheme? _dynamicLightColorScheme;
  ColorScheme? _dynamicDarkColorScheme;
  static final Logger _logger = Logger();

  ThemeManager(this._storageService) {
    _loadThemeSettings();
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

  // Getters
  AppThemeMode get themeMode => _themeMode;
  bool get useDynamicColor => _useDynamicColor;
  Color get seedColor => _seedColor;
  ColorScheme? get dynamicLightColorScheme => _dynamicLightColorScheme;
  ColorScheme? get dynamicDarkColorScheme => _dynamicDarkColorScheme;

  // 获取当前的亮色主题
  ThemeData get lightTheme {
    ColorScheme colorScheme;

    if (_useDynamicColor && _dynamicLightColorScheme != null) {
      colorScheme = _dynamicLightColorScheme!;
    } else {
      colorScheme = ColorScheme.fromSeed(
        seedColor: _seedColor,
        brightness: Brightness.light,
      );
    }

    return _buildTheme(colorScheme, AppSemanticColors.light);
  }

  // 获取当前的暗色主题
  ThemeData get darkTheme {
    ColorScheme colorScheme;

    if (_useDynamicColor && _dynamicDarkColorScheme != null) {
      colorScheme = _dynamicDarkColorScheme!;
    } else {
      colorScheme = ColorScheme.fromSeed(
        seedColor: _seedColor,
        brightness: Brightness.dark,
      );
    }

    return _buildTheme(colorScheme, AppSemanticColors.dark);
  }

  ThemeData _buildTheme(ColorScheme colorScheme, AppSemanticColors semantic) {
    final fontFallback = _getFontFallback();
    final isDark = colorScheme.brightness == Brightness.dark;
    final blue = !isDark && _blueSky;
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
    return ThemeData(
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

  // 获取Flutter的ThemeMode
  ThemeMode get flutterThemeMode {
    switch (_themeMode) {
      case AppThemeMode.light:
        return ThemeMode.light;
      case AppThemeMode.dark:
        return ThemeMode.dark;
      case AppThemeMode.system:
        return ThemeMode.system;
    }
  }

  // 初始化动态颜色
  Future<void> initializeDynamicColor() async {
    final corePalette = await DynamicColorPlugin.getCorePalette();
    if (corePalette != null) {
      _dynamicLightColorScheme = corePalette.toColorScheme();
      _dynamicDarkColorScheme = corePalette.toColorScheme(
        brightness: Brightness.dark,
      );
      notifyListeners();
    }
  }

  // 设置主题模式
  Future<void> setThemeMode(AppThemeMode mode) async {
    if (_themeMode != mode) {
      _themeMode = mode;
      await _storageService.saveThemeMode(mode.name);
      notifyListeners();
    }
  }

  // 设置是否使用动态颜色
  Future<void> setUseDynamicColor(bool useDynamic) async {
    if (_useDynamicColor != useDynamic) {
      _useDynamicColor = useDynamic;
      await _storageService.saveUseDynamicColor(useDynamic);
      notifyListeners();
    }
  }

  // 设置种子颜色
  Future<void> setSeedColor(Color color) async {
    if (_seedColor != color) {
      _seedColor = color;
      await _storageService.saveSeedColor(color.toARGB32());
      notifyListeners();
    }
  }

  // 加载主题设置
  Future<void> _loadThemeSettings() async {
    try {
      // 加载主题模式
      final themeModeString = await _storageService.loadThemeMode();
      if (themeModeString != null) {
        _themeMode = AppThemeMode.values.firstWhere(
          (mode) => mode.name == themeModeString,
          orElse: () => AppThemeMode.system,
        );
      }

      // 加载动态颜色设置
      final useDynamic = await _storageService.loadUseDynamicColor();
      if (useDynamic != null) {
        _useDynamicColor = useDynamic;
      }

      _blueSky = await _storageService.loadBlueSky();

      // 加载种子颜色
      final seedColorValue = await _storageService.loadSeedColor();
      if (seedColorValue != null) {
        _seedColor = Color(seedColorValue);
      }

      notifyListeners();
    } catch (e) {
      if (kDebugMode) {
        _logger.e('加载主题设置失败: $e');
      }
    }
  }
}
