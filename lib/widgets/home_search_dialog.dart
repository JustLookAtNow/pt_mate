import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_models.dart';
import '../models/home_search_request.dart';
import '../services/theme/app_tokens.dart';
import 'pigeon.dart';
import 'pigeon_search_field.dart';

class HomeSearchDialog extends StatefulWidget {
  const HomeSearchDialog({
    super.key,
    required this.categories,
    required this.selectedCategoryIndex,
    required this.keyword,
    required this.initialMode,
    required this.searchConfigs,
    this.autofocus = false,
    this.selectedStrategy,
    this.supportsCurrentSiteSearch = true,
    this.supportsCategories = true,
    this.onConfigureAggregate,
  });

  final List<SearchCategoryConfig> categories;
  final int selectedCategoryIndex;
  final String keyword;
  final HomeSearchMode initialMode;
  final List<AggregateSearchConfig> searchConfigs;
  final bool autofocus;
  final String? selectedStrategy;
  final bool supportsCurrentSiteSearch;
  final bool supportsCategories;
  final Future<List<AggregateSearchConfig>?> Function()? onConfigureAggregate;

  @override
  State<HomeSearchDialog> createState() => _HomeSearchDialogState();
}

class _HomeSearchDialogState extends State<HomeSearchDialog> {
  late final TextEditingController _keywordController;
  late HomeSearchMode _mode;
  late int _selectedCategoryIndex;
  late List<AggregateSearchConfig> _searchConfigs;
  String? _selectedStrategy;
  bool _isConfiguringAggregate = false;

  @override
  void initState() {
    super.initState();
    _keywordController = TextEditingController(text: widget.keyword);
    _mode = widget.initialMode;
    _selectedCategoryIndex = widget.selectedCategoryIndex;
    _updateSearchConfigs(widget.searchConfigs, widget.selectedStrategy);
  }

  void _updateSearchConfigs(
    List<AggregateSearchConfig> configs,
    String? preferredStrategy,
  ) {
    _searchConfigs = configs.where((config) => config.isActive).toList();
    _selectedStrategy =
        _searchConfigs.any((config) => config.id == preferredStrategy)
        ? preferredStrategy
        : (_searchConfigs
                      .where((config) => config.isAllSitesType)
                      .firstOrNull ??
                  _searchConfigs.firstOrNull)
              ?.id;
  }

  bool get _canSubmit =>
      !_isConfiguringAggregate &&
      (_mode == HomeSearchMode.currentSite
          ? widget.supportsCurrentSiteSearch
          : _selectedStrategy != null);

  void _submit() {
    if (!_canSubmit) return;
    Navigator.of(context).pop(
      HomeSearchRequest(
        mode: _mode,
        keyword: _keywordController.text,
        categoryIndex:
            _mode == HomeSearchMode.currentSite && widget.supportsCategories
            ? _selectedCategoryIndex
            : null,
        strategyId: _mode == HomeSearchMode.aggregate
            ? _selectedStrategy
            : null,
      ),
    );
  }

  Future<void> _configureAggregate() async {
    final configure = widget.onConfigureAggregate;
    if (configure == null || _isConfiguringAggregate) return;
    FocusScope.of(context).unfocus();
    setState(() => _isConfiguringAggregate = true);
    try {
      final configs = await configure();
      if (!mounted) return;
      setState(() {
        if (configs != null) {
          _updateSearchConfigs(configs, _selectedStrategy);
        }
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('更新聚合搜索设置失败，请重试')));
    } finally {
      if (mounted) {
        setState(() => _isConfiguringAggregate = false);
      }
    }
  }

  Widget _buildScopeOption({
    required HomeSearchMode mode,
    required String title,
    required IconData icon,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = _mode == mode;
    final foreground = selected ? PigeonPalette.ink : colors.onSurfaceVariant;
    return Expanded(
      child: Semantics(
        key: ValueKey('home-search-mode-${mode.name}'),
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: Material(
          color: selected ? PigeonPalette.gold : Colors.transparent,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => setState(() => _mode = mode),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 19, color: foreground),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChoices() {
    final theme = Theme.of(context);
    final currentSite = _mode == HomeSearchMode.currentSite;
    if (currentSite && !widget.supportsCurrentSiteSearch) {
      return const Text('当前站点不支持搜索，可切换到聚合搜索');
    }
    if (currentSite && !widget.supportsCategories) {
      return const SizedBox.shrink();
    }
    final labels = currentSite
        ? widget.categories.map((category) => category.displayName).toList()
        : _searchConfigs.map((config) => config.name).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          currentSite ? '选择分类' : '搜索策略',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        if (labels.isEmpty)
          Text(currentSite ? '暂无可用分类' : '暂无可用策略')
        else
          _SearchOptionGrid(
            key: ValueKey(_mode),
            labels: labels,
            selectedIndex: currentSite
                ? _selectedCategoryIndex
                : _searchConfigs.indexWhere(
                    (config) => config.id == _selectedStrategy,
                  ),
            viewportKey: ValueKey(
              currentSite
                  ? 'category-list-viewport'
                  : 'aggregate-search-strategy-list',
            ),
            itemKeys: [
              for (var index = 0; index < labels.length; index++)
                ValueKey(
                  currentSite
                      ? 'category-item-$index'
                      : 'aggregate-search-strategy-${_searchConfigs[index].id}',
                ),
            ],
            onChanged: (index) => setState(() {
              if (currentSite) {
                _selectedCategoryIndex = index;
              } else {
                _selectedStrategy = _searchConfigs[index].id;
              }
            }),
          ),
        if (!currentSite) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('aggregate-search-settings-button'),
              onPressed:
                  widget.onConfigureAggregate == null || _isConfiguringAggregate
                  ? null
                  : _configureAggregate,
              icon: _isConfiguringAggregate
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.settings_outlined, size: 18),
              label: const Text('聚合搜索设置'),
            ),
          ),
        ],
      ],
    );
  }

  @override
  void dispose() {
    _keywordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dialogWidth = math.min(MediaQuery.sizeOf(context).width - 32, 640.0);
    final keyword = PigeonSearchField(
      fieldKey: const ValueKey('search-keyword-field'),
      controller: _keywordController,
      autofocus: widget.autofocus,
      hint: '输入关键词（可选）',
      onSubmitted: (_) => _submit(),
      suffixIcon: ValueListenableBuilder(
        valueListenable: _keywordController,
        builder: (context, value, _) => value.text.isEmpty
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: '清空关键词',
                icon: const Icon(Icons.close_rounded, size: 19),
                onPressed: _keywordController.clear,
              ),
      ),
    );
    return AlertDialog(
      key: const ValueKey('home-search-dialog'),
      scrollable: true,
      backgroundColor: theme.scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      constraints: BoxConstraints.tightFor(width: dialogWidth),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      titlePadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      title: Row(
        children: [
          Flexible(
            child: Text(
              widget.autofocus ? '搜索资源' : '分类筛选',
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Image.asset(
              'assets/pigeon/trail.webp',
              color: theme.brightness == Brightness.light
                  ? const Color(0xffffa414)
                  : null,
              colorBlendMode: BlendMode.modulate,
              width: 119,
              height: 44,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: dialogWidth - 40,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.autofocus) ...[keyword, const SizedBox(height: 14)],
            Container(
              key: const ValueKey('home-search-mode-selector'),
              padding: const EdgeInsets.all(3),
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: colors.onSurface.withValues(alpha: .065),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildScopeOption(
                      mode: HomeSearchMode.currentSite,
                      title: '当前站点',
                      icon: Icons.dns_outlined,
                    ),
                    _buildScopeOption(
                      mode: HomeSearchMode.aggregate,
                      title: '全站搜索',
                      icon: Icons.public_outlined,
                    ),
                  ],
                ),
              ),
            ),
            if (_mode == HomeSearchMode.aggregate ||
                widget.supportsCategories ||
                !widget.supportsCurrentSiteSearch) ...[
              const SizedBox(height: 16),
              _buildChoices(),
            ],
            if (!widget.autofocus) ...[const SizedBox(height: 14), keyword],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            foregroundColor: colors.onSurfaceVariant,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          ),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('home-search-submit-button'),
          onPressed: _canSubmit ? _submit : null,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          ),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

/// The home dialog has its own grid so other search pages keep their layout.
class _SearchOptionGrid extends StatefulWidget {
  const _SearchOptionGrid({
    super.key,
    required this.labels,
    required this.itemKeys,
    required this.selectedIndex,
    required this.viewportKey,
    required this.onChanged,
  });

  final List<String> labels;
  final List<Key> itemKeys;
  final int selectedIndex;
  final Key viewportKey;
  final ValueChanged<int> onChanged;

  @override
  State<_SearchOptionGrid> createState() => _SearchOptionGridState();
}

class _SearchOptionGridState extends State<_SearchOptionGrid> {
  final _scrollController = ScrollController();
  bool _alignmentScheduled = false;
  bool _hasInteracted = false;
  (int, double, double)? _alignedLayout;

  void _scheduleAlignment(int columns, double tileHeight, double height) {
    final layout = (columns, tileHeight, height);
    if (_hasInteracted || _alignmentScheduled || _alignedLayout == layout) {
      return;
    }
    _alignmentScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _alignmentScheduled = false;
      if (!mounted ||
          _hasInteracted ||
          !_scrollController.hasClients ||
          widget.selectedIndex < 0 ||
          widget.selectedIndex >= widget.labels.length) {
        return;
      }
      final position = _scrollController.position;
      final row = widget.selectedIndex ~/ columns;
      final itemCenter = 4 + row * (tileHeight + 10) + tileHeight / 2;
      _scrollController.jumpTo(
        (itemCenter - position.viewportDimension / 2).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
      _alignedLayout = layout;
    });
  }

  @override
  void didUpdateWidget(covariant _SearchOptionGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.itemKeys, widget.itemKeys)) {
      _hasInteracted = false;
      _alignedLayout = null;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fontSize = theme.textTheme.bodyMedium?.fontSize ?? 14;
    final scaledFontSize = MediaQuery.textScalerOf(context).scale(fontSize);
    final tileHeight = math.max(48.0, scaledFontSize * 2.5 + 14);
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            ((constraints.maxWidth - 8 + 10) /
                    (86 * (scaledFontSize / fontSize) + 10))
                .floor()
                .clamp(2, 6);
        final rows = (widget.labels.length / columns).ceil();
        final height = math.min(
          rows * (tileHeight + 10) - 10 + 8,
          (availableHeight * 0.32)
              .clamp(tileHeight + 8, math.max(200.0, tileHeight + 8))
              .toDouble(),
        );
        _scheduleAlignment(columns, tileHeight, height);
        return SizedBox(
          height: height,
          child: Material(
            key: widget.viewportKey,
            type: MaterialType.transparency,
            clipBehavior: Clip.hardEdge,
            child: NotificationListener<ScrollStartNotification>(
              onNotification: (notification) {
                if (notification.dragDetails != null) _hasInteracted = true;
                return false;
              },
              child: GridView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.all(4),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: tileHeight,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: widget.labels.length,
                itemBuilder: (context, index) {
                  final selected = index == widget.selectedIndex;
                  final borderRadius = BorderRadius.circular(12);
                  return Tooltip(
                    message: widget.labels[index],
                    excludeFromSemantics: true,
                    child: Semantics(
                      key: widget.itemKeys[index],
                      button: true,
                      selected: selected,
                      inMutuallyExclusiveGroup: true,
                      child: Stack(
                        fit: StackFit.expand,
                        clipBehavior: Clip.none,
                        children: [
                          Material(
                            color: selected
                                ? Color.lerp(
                                    colors.surface,
                                    PigeonPalette.gold,
                                    .17,
                                  )
                                : colors.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: borderRadius,
                              side: BorderSide(
                                width: selected ? 1.6 : 1,
                                color: selected
                                    ? PigeonPalette.gold
                                    : colors.outlineVariant.withValues(
                                        alpha: .55,
                                      ),
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              borderRadius: borderRadius,
                              onTap: () {
                                _hasInteracted = true;
                                widget.onChanged(index);
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: _SearchOptionLabel(
                                  label: widget.labels[index],
                                  style: theme.textTheme.bodyMedium!.copyWith(
                                    color: colors.onSurface,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (selected)
                            Positioned(
                              top: -4,
                              right: -4,
                              child: IgnorePointer(
                                child: ExcludeSemantics(
                                  child: const PigeonCheck(
                                    key: ValueKey(
                                      'home-search-selection-marker',
                                    ),
                                    size: 14,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Fit names into two lines without taking space away for the selection marker.
class _SearchOptionLabel extends StatelessWidget {
  const _SearchOptionLabel({required this.label, required this.style});

  final String label;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final baseFontSize = style.fontSize ?? 14;
    final minFontSize = math.max(10.0, baseFontSize * 0.75);
    return LayoutBuilder(
      builder: (context, constraints) {
        var fontSize = baseFontSize;
        final painter = TextPainter(
          maxLines: 2,
          textDirection: textDirection,
          textScaler: textScaler,
          locale: locale,
        );
        while (true) {
          painter.text = TextSpan(
            text: label,
            style: style.copyWith(fontSize: fontSize, height: 1.25),
          );
          painter.layout(maxWidth: constraints.maxWidth);
          if ((!painter.didExceedMaxLines &&
                  painter.height <= constraints.maxHeight) ||
              fontSize <= minFontSize) {
            break;
          }
          fontSize = math.max(minFontSize, fontSize - 0.5);
        }
        painter.dispose();
        return Center(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            textScaler: textScaler,
            locale: locale,
            style: style.copyWith(fontSize: fontSize, height: 1.25),
          ),
        );
      },
    );
  }
}
