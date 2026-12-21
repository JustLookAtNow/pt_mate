import 'package:material_ui/material_ui.dart';

/// 表单和搜索共用纸面、文字与交互色，搜索使用胶囊轮廓。
abstract final class PigeonFields {
  static InputDecorationThemeData theme(
    ColorScheme colors, {
    bool search = false,
  }) {
    final dark = colors.brightness == Brightness.dark;
    final ink = colors.onSurface;
    final muted = colors.onSurfaceVariant;
    final focus = dark ? const Color(0xffffc451) : const Color(0xffbc600b);
    final radius = BorderRadius.circular(search ? 32 : 14);
    OutlineInputBorder edge(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: color, width: width),
        );
    final normal = edge(ink.withValues(alpha: dark ? .26 : .16));
    final icon = WidgetStateColor.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return muted.withValues(alpha: .5);
      }
      if (states.contains(WidgetState.error)) return colors.error;
      return states.contains(WidgetState.focused) ? focus : ink;
    });
    return InputDecorationThemeData(
      isDense: true,
      filled: true,
      fillColor: WidgetStateColor.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return colors.surfaceContainerHigh;
        }
        if (states.contains(WidgetState.focused)) {
          return dark ? const Color(0xff242f66) : Colors.white;
        }
        return dark ? const Color(0xff141c43) : colors.surfaceContainerLowest;
      }),
      hoverColor: ink.withValues(alpha: .035),
      contentPadding: EdgeInsets.symmetric(
        horizontal: search ? 18 : 14,
        vertical: search ? 12 : 14,
      ),
      border: normal,
      enabledBorder: normal,
      disabledBorder: edge(ink.withValues(alpha: .10)),
      focusedBorder: edge(focus, 2),
      errorBorder: edge(colors.error, 1.5),
      focusedErrorBorder: edge(colors.error, 2),
      prefixIconColor: icon,
      suffixIconColor: icon,
      hintStyle: TextStyle(
        color: muted,
        fontSize: 14,
        fontWeight: FontWeight.w400,
      ),
      labelStyle: TextStyle(
        color: muted,
        fontSize: 15,
        fontWeight: FontWeight.w500,
      ),
      floatingLabelStyle: TextStyle(color: icon, fontWeight: FontWeight.w700),
      errorMaxLines: 3,
    );
  }
}
