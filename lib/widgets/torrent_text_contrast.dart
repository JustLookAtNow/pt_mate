import 'package:flutter_bbcode/flutter_bbcode.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';

/// 仅用于夜间模式下绘制在详情卡片上的文字。
Color _readableColor(Color foreground, Color background) {
  if (foreground.a == 0) return foreground;
  final minimum = (background.computeLuminance() + .05) * 4.5 - .05;
  final visible = Color.alphaBlend(foreground, background);
  if (visible.computeLuminance() >= minimum) return foreground;

  // 逐步混入白色，尽量保留发布者的强调色。
  for (var step = 1; step < 10; step++) {
    final lighter = Color.lerp(visible, Colors.white, step / 10)!;
    if (lighter.computeLuminance() >= minimum) return lighter;
  }
  return Colors.white;
}

class DetailColorTag extends ColorTag {
  DetailColorTag(this.background);
  final Color background;

  @override
  TextStyle transformStyle(
    TextStyle oldStyle,
    Map<String, String>? attributes,
  ) {
    final style = super.transformStyle(oldStyle, attributes);
    final color = style.color;
    return color == null
        ? style
        : style.copyWith(color: _readableColor(color, background));
  }
}

class DetailHtmlFactory extends WidgetFactory {
  DetailHtmlFactory(this.background);
  final Color background;

  // 此时 HTML 属性和内联 CSS 均已解析，直接使用渲染器得到的文字颜色。
  @override
  void parseStyleDisplay(BuildTree tree, String? value) {
    super.parseStyleDisplay(tree, value);
    if (tree.getStyle('color') == null) return;
    for (var node = tree; ; node = node.parent) {
      for (final name in const ['background', 'background-color']) {
        final style = node.getStyle(name);
        if (style != null && style.term?.toLowerCase() != 'transparent') {
          return;
        }
      }
      if (node.element.attributes.containsKey('bgcolor')) return;
      if (!node.hasParent) break;
    }
    tree.inherit<Color>((resolved, surface) {
      final color = resolved.get<TextStyle>()?.color;
      if (color == null) return resolved;
      final readable = _readableColor(color, surface);
      return readable == color
          ? resolved
          : resolved.copyWith(style: TextStyle(color: readable));
    }, background);
  }
}
