import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../services/theme/app_tokens.dart';
import '../services/theme/pigeon_buttons.dart';
import '../utils/screen_utils.dart';
import 'pigeon_transitions.dart';

mixin FloatingActionVisibility<T extends StatefulWidget> on State<T> {
  bool showFloatingActions = true;

  void setFloatingActionsVisible(bool visible) {
    if (mounted && visible != showFloatingActions) {
      setState(() => showFloatingActions = visible);
    }
  }

  Widget floatingActions(
    PigeonFloatingActions? actions,
  ) => PigeonReveal.floating(
    child: showFloatingActions && actions != null && actions.children.isNotEmpty
        ? actions
        : null,
  );

  // 只响应用户纵向滚动，跳转评论、横滑标签和惯性回弹不改变按钮状态。
  Widget trackFloatingActions(Widget child) {
    return NotificationListener<UserScrollNotification>(
      onNotification: (event) {
        final metrics = event.metrics;
        if (event.depth == 0 &&
            metrics.axis == Axis.vertical &&
            metrics.maxScrollExtent > metrics.minScrollExtent &&
            event.direction != ScrollDirection.idle) {
          setFloatingActionsVisible(event.direction == ScrollDirection.forward);
        }
        return false;
      },
      child: child,
    );
  }
}

class PigeonFloatingActions extends StatelessWidget {
  const PigeonFloatingActions({super.key, required this.children});

  final List<Widget> children;
  static const _size = 48.0;
  static const _gap = 12.0;

  static double bottomClearance(BuildContext context, int count) {
    if (count == 0) return 0;
    final rows = ScreenUtils.isLargeScreen(context) ? 1 : count;
    return 2 * kFloatingActionButtonMargin + rows * _size + (rows - 1) * _gap;
  }

  @override
  Widget build(BuildContext context) => Flex(
    direction: ScreenUtils.isLargeScreen(context)
        ? Axis.horizontal
        : Axis.vertical,
    mainAxisSize: MainAxisSize.min,
    spacing: _gap,
    children: children,
  );
}

class PigeonFloatingAction extends StatelessWidget {
  const PigeonFloatingAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.fill,
    this.iconColor,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? fill;
  final Color? iconColor;

  ButtonStyle _secondaryStyle(ThemeData theme) {
    final (surface, edge, shadow) = switch ((
      theme.brightness,
      theme.extension<PigeonPalette>()?.blue,
    )) {
      (Brightness.dark, _) => (
        const Color(0xff354581),
        const Color(0xff91a5f4),
        const Color(0xee040824),
      ),
      (_, true) => (
        const Color(0xffddf1ff),
        const Color(0xff81b9e4),
        const Color(0x99326088),
      ),
      _ => (
        const Color(0xfffff0cc),
        const Color(0xffe6b462),
        const Color(0x99995818),
      ),
    };
    return OutlinedButton.styleFrom(
      backgroundColor: surface,
      foregroundColor: theme.colorScheme.onSurface,
      side: BorderSide(color: edge, width: 1.25),
      shadowColor: shadow,
    ).copyWith(elevation: PigeonButtons.elevation(6));
  }

  @override
  Widget build(BuildContext context) {
    final desktop = ScreenUtils.isLargeScreen(context);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final style =
        (fill == null
                ? _secondaryStyle(theme)
                : (fill == PigeonPalette.orange
                          ? const ButtonStyle()
                          : PigeonButtons.solid(fill!, PigeonPalette.ink))
                      .copyWith(
                        side: WidgetStatePropertyAll(
                          BorderSide(
                            color: dark ? Colors.white54 : Colors.white70,
                          ),
                        ),
                      ))
            .merge(
              FilledButton.styleFrom(
                shape: desktop ? const StadiumBorder() : const CircleBorder(),
                minimumSize: desktop
                    ? const Size(0, 44)
                    : const Size.square(PigeonFloatingActions._size),
                padding: desktop
                    ? const EdgeInsets.symmetric(horizontal: 16)
                    : EdgeInsets.zero,
                visualDensity: VisualDensity.standard,
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
            );
    final glyph = PigeonAnimatedIcon(
      icon,
      size: desktop ? 20 : 24,
      color: iconColor,
    );
    final child = desktop
        ? Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [glyph, Text(label)],
          )
        : glyph;
    final button = fill == null
        ? OutlinedButton(style: style, onPressed: onPressed, child: child)
        : FilledButton(style: style, onPressed: onPressed, child: child);
    return desktop ? button : Tooltip(message: label, child: button);
  }
}
