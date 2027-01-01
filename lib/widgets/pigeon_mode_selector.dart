import 'package:material_ui/material_ui.dart';

import '../services/theme/app_tokens.dart';
import '../services/theme/pigeon_motion.dart';

/// 两种模式共用一块选中底色，文字和点击区域保持不动。
class PigeonModeSelector<T> extends StatelessWidget {
  const PigeonModeSelector({
    super.key,
    required this.value,
    required this.first,
    required this.second,
    required this.onChanged,
  });

  final T value;
  final ({T value, IconData icon, String label, Key? key}) first;
  final ({T value, IconData icon, String label, Key? key}) second;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: theme.colorScheme.onSurface.withValues(alpha: .065),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: PigeonMotion.duration(context, PigeonMotion.release),
              curve: PigeonMotion.easeOut,
              alignment: value == first.value
                  ? AlignmentDirectional.centerStart
                  : AlignmentDirectional.centerEnd,
              child: const FractionallySizedBox(
                widthFactor: .5,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: StadiumBorder(),
                    color: PigeonPalette.gold,
                  ),
                ),
              ),
            ),
          ),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final option in [first, second])
                  Expanded(
                    child: Semantics(
                      key: option.key,
                      selected: option.value == value,
                      inMutuallyExclusiveGroup: true,
                      child: TextButton.icon(
                        onPressed: () => onChanged(option.value),
                        style: TextButton.styleFrom(
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 48),
                          visualDensity: VisualDensity.standard,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          foregroundColor: option.value == value
                              ? PigeonPalette.ink
                              : theme.colorScheme.onSurfaceVariant,
                          textStyle: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        icon: Icon(option.icon, size: 20),
                        label: Text(option.label),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
