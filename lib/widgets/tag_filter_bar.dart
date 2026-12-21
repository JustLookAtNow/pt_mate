import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/app_models.dart';
import '../services/settings/display_settings_manager.dart';

/// 标签过滤栏 Widget
///
/// 提供标签的包含/排除筛选功能:
/// - 短按: 在"未选择 ↔ 包含"之间切换
/// - 长按/右键: 切换到"排除"状态
class TagFilterBar extends StatelessWidget {
  /// 包含的标签集合
  final Set<TagType> includedTags;

  /// 排除的标签集合
  final Set<TagType> excludedTags;

  /// 包含标签变化时的回调
  final ValueChanged<Set<TagType>> onIncludedChanged;

  /// 排除标签变化时的回调
  final ValueChanged<Set<TagType>> onExcludedChanged;

  /// 自定义padding,默认为 EdgeInsets.fromLTRB(12.0, 0, 12.0, 8.0)
  final EdgeInsetsGeometry? padding;

  /// 用于首页移动端的紧凑外观。
  final bool compact;

  const TagFilterBar({
    super.key,
    required this.includedTags,
    required this.excludedTags,
    required this.onIncludedChanged,
    required this.onExcludedChanged,
    this.padding,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final visibleTagNames = context.select<DisplaySettingsManager, Set<String>>(
      (settings) => settings.visibleTags,
    );
    final allTags = TagType.values
        .where((tag) => visibleTagNames.contains(tag.name))
        .toList();
    if (allTags.isEmpty) return const SizedBox.shrink();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding ?? const EdgeInsets.fromLTRB(12.0, 0, 12.0, 8.0),
      child: Row(
        children: allTags.map((tag) {
          final isIncluded = includedTags.contains(tag);
          final isExcluded = excludedTags.contains(tag);

          Color backgroundColor;
          Color foregroundColor;
          Color borderColor;
          IconData? icon;

          if (isIncluded) {
            // 包含状态: 使用标签颜色的加深版本
            backgroundColor = tag.color.withValues(alpha: 0.2);
            foregroundColor = tag.color;
            borderColor = tag.color.withValues(alpha: 0.6);
            icon = Icons.check_circle_outline;
          } else if (isExcluded) {
            // 排除状态: 红色背景
            backgroundColor = Theme.of(context).colorScheme.errorContainer
                .withValues(alpha: 0.5);
            foregroundColor = Theme.of(context).colorScheme.error;
            borderColor = Theme.of(context).colorScheme.error
                .withValues(alpha: 0.6);
            icon = Icons.cancel_outlined;
          } else {
            // 未选中状态: 使用标签原本的颜色
            backgroundColor = tag.color.withValues(alpha: 0.15);
            foregroundColor = tag.color;
            borderColor = tag.color.withValues(alpha: 0.3);
          }

          if (!isExcluded) {
            final dark = Theme.of(context).brightness == Brightness.dark;
            backgroundColor = Color.lerp(
              Colors.white,
              tag.color,
              isIncluded ? .56 : .32,
            )!;
            foregroundColor = Color.lerp(
              const Color(0xff071128),
              tag.color,
              .26,
            )!;
            borderColor = isIncluded
                ? foregroundColor
                : dark
                ? Colors.transparent
                : Colors.white60;
          }
          final chip = AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 12,
              vertical: compact ? 4 : 6,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(
                    backgroundColor,
                    Colors.white,
                    isExcluded ? 0 : .22,
                  )!,
                  backgroundColor,
                ],
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x22101e46),
                  blurRadius: 3,
                  offset: Offset(0, 2),
                ),
              ],
              borderRadius: BorderRadius.circular(compact ? 7 : 8),
              border: Border.all(color: borderColor, width: compact ? 1 : 1.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: compact ? 14 : 16, color: foregroundColor),
                  SizedBox(width: compact ? 3 : 4),
                ],
                Text(
                  tag.content,
                  style: TextStyle(
                    color: foregroundColor,
                    fontSize: compact ? 12 : 13,
                    fontWeight: (isIncluded || isExcluded)
                        ? FontWeight.bold
                        : FontWeight.w500,
                  ),
                ),
              ],
            ),
          );
          return Padding(
            padding: EdgeInsets.only(right: compact ? 5 : 8),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // 短按: 在未选择↔包含之间切换
              onTap: () {
                final newIncluded = Set<TagType>.from(includedTags);
                final newExcluded = Set<TagType>.from(excludedTags);

                if (isIncluded) {
                  newIncluded.remove(tag);
                } else if (isExcluded) {
                  newExcluded.remove(tag);
                } else {
                  newIncluded.add(tag);
                }

                onIncludedChanged(newIncluded);
                onExcludedChanged(newExcluded);
              },
              // 长按: 切换到排除状态
              onLongPress: () {
                HapticFeedback.mediumImpact();
                final newIncluded = Set<TagType>.from(includedTags);
                final newExcluded = Set<TagType>.from(excludedTags);

                newIncluded.remove(tag);
                if (isExcluded) {
                  newExcluded.remove(tag);
                } else {
                  newExcluded.add(tag);
                }

                onIncludedChanged(newIncluded);
                onExcludedChanged(newExcluded);
              },
              // 鼠标右键: 切换到排除状态
              onSecondaryTap: () {
                final newIncluded = Set<TagType>.from(includedTags);
                final newExcluded = Set<TagType>.from(excludedTags);

                newIncluded.remove(tag);
                if (isExcluded) {
                  newExcluded.remove(tag);
                } else {
                  newExcluded.add(tag);
                }

                onIncludedChanged(newIncluded);
                onExcludedChanged(newExcluded);
              },
              child: compact
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: chip,
                    )
                  : chip,
            ),
          );
        }).toList(),
      ),
    );
  }
}
