import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/theme/app_tokens.dart';
import 'pigeon.dart';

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
                suffixIcon: Icon(open ? Icons.expand_less : Icons.expand_more),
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

class PigeonSortOption extends StatelessWidget {
  const PigeonSortOption({
    super.key,
    required this.selected,
    required this.icon,
    required this.label,
  });
  final bool selected;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected
              ? Color.lerp(colors.surfaceContainerLow, PigeonPalette.gold, .23)
              : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: colors.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, style: TextStyle(color: colors.onSurface)),
            ),
            if (selected) const PigeonCheck(),
          ],
        ),
      ),
    );
  }
}
