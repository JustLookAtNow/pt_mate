import 'package:material_ui/material_ui.dart';

import 'pigeon_transitions.dart';

/// 两种搜索结果共用，按站点能力保留可用的批量操作。
class PigeonSelectionBar extends StatelessWidget {
  const PigeonSelectionBar({
    super.key,
    required this.visible,
    required this.busy,
    required this.count,
    required this.total,
    required this.onCancel,
    required this.onSelectAll,
    this.onFavorite,
    this.onDownload,
  });

  final bool visible;
  final bool busy;
  final int count;
  final int total;
  final VoidCallback onCancel;
  final ValueChanged<bool> onSelectAll;
  final VoidCallback? onFavorite;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    const style = ButtonStyle(
      padding: WidgetStatePropertyAll(EdgeInsets.zero),
      textStyle: WidgetStatePropertyAll(
        TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
    final disabled = busy || count == 0;
    return PigeonReveal(
      child: !visible
          ? null
          : Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: busy ? null : onCancel,
                        style: style,
                        child: const Text('取消'),
                      ),
                    ),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => onSelectAll(count != total),
                        style: style,
                        child: Text(count == total ? '全不选' : '全选'),
                      ),
                    ),
                    if (onFavorite != null)
                      Expanded(
                        child: OutlinedButton(
                          onPressed: disabled ? null : onFavorite,
                          style: style,
                          child: Text('收藏 ($count)'),
                        ),
                      ),
                    if (onDownload != null)
                      Expanded(
                        child: FilledButton(
                          onPressed: disabled ? null : onDownload,
                          style: style,
                          child: Text('下载 ($count)'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
