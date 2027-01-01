import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/theme/app_tokens.dart';
import '../services/theme/pigeon_motion.dart';
import 'pigeon.dart';
import 'pigeon_transitions.dart';

/// Anchored to the entire field, including when opened by a trailing icon.
class PigeonMenu extends StatelessWidget {
  const PigeonMenu({
    super.key,
    required this.items,
    required this.builder,
    this.selectedIndex = -1,
    this.onSelected,
    this.dividerAfterFirst = false,
    this.preferAbove = false,
  });

  final List<Widget> items;
  final int selectedIndex;
  final ValueChanged<int>? onSelected;
  final Widget Function(BuildContext, VoidCallback?, bool) builder;
  final bool dividerAfterFirst;
  final bool preferAbove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, bounds) {
        const rowHeight = 48.0;
        final maxHeight = math.min(
          5 * rowHeight + 17,
          MediaQuery.sizeOf(context).height * .45,
        );
        return MenuAnchor(
          animated: !PigeonMotion.reduced(context),
          alignmentOffset: const Offset(0, 5),
          consumeOutsideTap: true,
          style: MenuStyle(
            minimumSize: WidgetStatePropertyAll(Size(bounds.maxWidth, 0)),
            maximumSize: WidgetStatePropertyAll(
              Size(bounds.maxWidth, maxHeight),
            ),
            padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
            backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerLow),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: colors.outlineVariant),
              ),
            ),
          ),
          menuChildren: [
            for (final (index, child) in items.indexed) ...[
              MenuItemButton(
                key: ValueKey('pigeon-menu-item-$index'),
                onPressed: () => onSelected?.call(index),
                style: pigeonMenuStyle(context, selectedIndex == index),
                child: SizedBox(
                  width: math.max(0, bounds.maxWidth - 36),
                  child: Semantics(
                    selected: index == selectedIndex,
                    child: Row(
                      children: [
                        Expanded(child: child),
                        if (selectedIndex == index) ...[
                          const SizedBox(width: 6),
                          const PigeonCheck(),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (index == 0 && dividerAfterFirst) const Divider(height: 5),
            ],
          ],
          builder: (context, controller, _) => builder(
            context,
            items.isEmpty || onSelected == null
                ? null
                : () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      FocusScope.of(context).unfocus();
                      // Let the native anchor flip when there is too little room.
                      final height = math.min(
                        maxHeight,
                        items.length * rowHeight +
                            12 +
                            (dividerAfterFirst ? 5 : 0),
                      );
                      final box = context.findRenderObject() as RenderBox;
                      final above =
                          box.localToGlobal(Offset.zero).dy -
                          MediaQuery.paddingOf(context).top;
                      controller.open(
                        position: preferAbove && above >= height + 12
                            ? Offset(0, -height - 5)
                            : null,
                      );
                    }
                  },
            controller.isOpen,
          ),
        );
      },
    );
  }
}

class PigeonDropdown<T> extends StatelessWidget {
  const PigeonDropdown({
    super.key,
    required this.initialValue,
    required this.items,
    required this.onChanged,
    this.validator,
    this.decoration = const InputDecoration(),
    this.dividerAfterFirst = false,
    this.preferAbove = false,
  });

  final T? initialValue;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final FormFieldValidator<T>? validator;
  final InputDecoration decoration;
  final bool dividerAfterFirst;
  final bool preferAbove;

  @override
  Widget build(BuildContext context) {
    return FormField<T>(
      key: ValueKey(initialValue),
      initialValue: initialValue,
      enabled: onChanged != null,
      validator: validator,
      builder: (field) {
        final selected = items.indexWhere((item) => item.value == field.value);
        return PigeonMenu(
          items: [for (final item in items) item.child],
          selectedIndex: selected,
          dividerAfterFirst: dividerAfterFirst,
          preferAbove: preferAbove,
          onSelected: onChanged == null
              ? null
              : (index) {
                  final next = items[index].value;
                  field.didChange(next);
                  onChanged!(next);
                },
          builder: (context, toggle, open) => InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: toggle,
            child: InputDecorator(
              isFocused: open,
              isEmpty: selected < 0,
              decoration: decoration.copyWith(
                enabled: toggle != null,
                errorText: field.errorText,
                suffixIcon: AnimatedRotation(
                  turns: open ? .5 : 0,
                  duration: PigeonMotion.duration(
                    context,
                    PigeonMotion.release,
                  ),
                  curve: PigeonMotion.easeOut,
                  child: const Icon(Icons.expand_more),
                ),
              ),
              child: selected < 0 ? null : items[selected].child,
            ),
          ),
        );
      },
    );
  }
}

ButtonStyle pigeonMenuStyle(BuildContext context, bool selected) {
  final colors = Theme.of(context).colorScheme;
  return MenuItemButton.styleFrom(
    visualDensity: VisualDensity.standard,
    minimumSize: const Size(0, 48),
    foregroundColor: colors.onSurface,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    backgroundColor: selected
        ? Color.lerp(colors.surfaceContainerLow, PigeonPalette.gold, .23)
        : null,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
}

/// 首页和聚合搜索共享排序入口、方向指示和选中状态。
class PigeonSortButton extends StatelessWidget {
  const PigeonSortButton({
    super.key,
    required this.options,
    required this.selected,
    required this.ascending,
    required this.onSelected,
    this.enabled = true,
  });

  final Map<String, String> options;
  final String selected;
  final bool ascending;
  final ValueChanged<String> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    animated: !PigeonMotion.reduced(context),
    alignmentOffset: const Offset(0, 5),
    menuChildren: [
      for (final entry in options.entries)
        MenuItemButton(
          onPressed: () => onSelected(entry.key),
          style: pigeonMenuStyle(context, selected == entry.key),
          leadingIcon: Icon(
            entry.key == 'none'
                ? Icons.clear
                : selected == entry.key && ascending
                ? Icons.arrow_upward
                : Icons.arrow_downward,
            size: 19,
          ),
          trailingIcon: selected == entry.key ? const PigeonCheck() : null,
          child: Semantics(
            selected: selected == entry.key,
            child: Text(entry.value),
          ),
        ),
    ],
    builder: (context, controller, _) => Tooltip(
      message: '排序',
      child: FilledButton.icon(
        onPressed: !enabled
            ? null
            : controller.isOpen
            ? controller.close
            : controller.open,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          side: selected == 'none'
              ? null
              : const BorderSide(color: PigeonPalette.ink),
        ),
        icon: PigeonAnimatedIcon(
          selected == 'none'
              ? Icons.sort_rounded
              : ascending
              ? Icons.arrow_upward
              : Icons.arrow_downward,
          size: 20,
        ),
        label: const Text('排序'),
      ),
    ),
  );
}
