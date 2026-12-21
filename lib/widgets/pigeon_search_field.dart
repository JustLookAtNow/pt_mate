import 'package:material_ui/material_ui.dart';

import '../services/theme/pigeon_fields.dart';

/// 站点、任务和弹窗搜索的统一外观。筛选逻辑由各页面处理。
class PigeonSearchField extends StatelessWidget {
  const PigeonSearchField({
    super.key,
    required this.controller,
    required this.hint,
    this.fieldKey,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.suffixIcon,
  });

  final TextEditingController controller;
  final String hint;
  final Key? fieldKey;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = PigeonFields.theme(theme.colorScheme, search: true);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color:
                theme.cardTheme.shadowColor?.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0 : .13,
                ) ??
                Colors.black12,
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: TextField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        style: theme.textTheme.bodyMedium,
        textInputAction: TextInputAction.search,
        onTapOutside: (_) => FocusScope.of(context).unfocus(),
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search_rounded, size: 22),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 44,
            minHeight: 44,
          ),
          suffixIcon: suffixIcon,
        ).applyDefaults(style),
      ),
    );
  }
}
