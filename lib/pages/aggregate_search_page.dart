import 'package:material_ui/material_ui.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter/rendering.dart';

import 'dart:math' as math;

import '../models/app_models.dart';
import '../models/batch_operation_models.dart';
import '../models/home_search_request.dart';
import '../services/storage/storage_service.dart';
import '../services/api/api_service.dart';
import '../services/image_http_client.dart';
import '../services/settings/display_settings_manager.dart';
import '../services/aggregate_search_service.dart';
import '../services/theme/app_tokens.dart';
import '../services/downloader/downloader_config.dart';
import '../services/downloader/downloader_service.dart';
import '../services/downloader/downloader_models.dart';
import '../services/local_download_service.dart';
import '../services/downloader/single_download_flow.dart';

import '../providers/aggregate_search_provider.dart';
import '../widgets/batch_progress_card.dart';
import '../widgets/torrent_list_item.dart';
import '../widgets/torrent_cover_gallery_viewer.dart';
import '../widgets/list_index_scroller.dart';
import '../widgets/torrent_download_dialog.dart';
import '../widgets/pigeon_dropdown.dart';
import '../widgets/tag_filter_bar.dart';
import 'torrent_detail_page.dart';

import 'package:pt_mate/utils/notification_helper.dart';

import '../utils/url_launcher_helper.dart';

class AggregateSearchView extends StatefulWidget {
  const AggregateSearchView({
    super.key,
    required this.request,
    required this.active,
    required this.onSearchRequested,
    required this.onExitRequested,
    this.onSelectionModeChanged,
    this.onSearchAvailabilityChanged,
    this.searchService,
  });

  final HomeSearchRequest request;
  final bool active;
  final VoidCallback onSearchRequested;
  final VoidCallback onExitRequested;
  final ValueChanged<bool>? onSelectionModeChanged;
  final ValueChanged<bool>? onSearchAvailabilityChanged;
  final AggregateSearchService? searchService;

  @override
  AggregateSearchViewState createState() => AggregateSearchViewState();
}

class AggregateSearchViewState extends State<AggregateSearchView> {
  late final AggregateSearchProvider _provider;
  AggregateSearchCancelToken? _operationCancelToken;
  bool _active = false;
  String _committedKeyword = '';
  String _committedStrategy = '';
  String _strategyName = '';

  // 选择模式相关状态
  bool _isSelectionMode = false;
  final Set<String> _selectedItems = <String>{};

  // 拖动与多选增强功能
  bool _isDraggingSelection = false;
  int? _dragStartIndex;
  int? _lastSelectedIndex;
  Set<String> _preDragSelectedItems = <String>{};
  final GlobalKey _listKey = GlobalKey();

  final ScrollController _listController = ScrollController();
  late final ListIndexScroller _listScroller = ListIndexScroller(
    controller: _listController,
    listViewKey: _listKey,
  );

  final Map<String, Color> _siteColors = {};
  bool _isFastScrolling = false;
  bool _retryingFailedSites = false;
  int _searchOperationGeneration = 0;
  double _headerProgress = 1;
  double _lastScrollOffset = 0;
  static const double _maxHideDistance = 200;

  BatchProgressState<AggregateSearchResultItem>? _batchProgress;
  final Map<String, BatchItemState> _batchItemStates =
      <String, BatchItemState>{};
  final Map<String, String> _batchItemErrors = <String, String>{};
  final Map<String, AggregateSearchResultItem> _batchTrackedItems =
      <String, AggregateSearchResultItem>{};

  Color _colorForSite(String siteId) {
    if (_siteColors.containsKey(siteId)) return _siteColors[siteId]!;
    Color color;
    try {
      final storage = Provider.of<StorageService>(context, listen: false);
      final sites = storage.siteConfigsCache ?? [];
      final site = sites.firstWhere(
        (s) => s.id == siteId,
        orElse: () => const SiteConfig(id: '', name: '', baseUrl: ''),
      );
      if (site.siteColor != null) {
        color = Color(site.siteColor!);
      } else {
        final primaries = Colors.primaries;
        color = primaries[(siteId.hashCode.abs()) % primaries.length];
      }
    } catch (_) {
      final primaries = Colors.primaries;
      color = primaries[(siteId.hashCode.abs()) % primaries.length];
    }
    _siteColors[siteId] = color;
    return color;
  }

  @override
  void initState() {
    super.initState();
    _provider = context.read<AggregateSearchProvider>();
    _active = widget.active;
    _listController.addListener(_handleListScroll);
    _scheduleRequest();
  }

  void _handleListScroll() {
    if (!_listController.hasClients) return;
    final offset = _listController.offset;
    final delta = offset - _lastScrollOffset;
    final progress = _isFastScrolling
        ? 0.0
        : (_headerProgress - delta / _maxHideDistance).clamp(0.0, 1.0);
    if (progress != _headerProgress) {
      setState(() => _headerProgress = progress);
    }
    _lastScrollOffset = offset;
  }

  @override
  void didUpdateWidget(AggregateSearchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active && _active) {
      _invalidateSearch(notify: false);
      _isSelectionMode = false;
      _selectedItems.clear();
      _isDraggingSelection = false;
      _dragStartIndex = null;
      _lastSelectedIndex = null;
      _preDragSelectedItems.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.active) return;
        _provider.setSearching(false);
        _provider.setSearchProgress(null);
        widget.onSelectionModeChanged?.call(false);
        widget.onSearchAvailabilityChanged?.call(true);
      });
    }
    if (widget.request.sequence != oldWidget.request.sequence) {
      _scheduleRequest();
    }
  }

  void _scheduleRequest() {
    _operationCancelToken?.cancel();
    final generation = ++_searchOperationGeneration;
    final request = widget.request;
    _active = widget.active;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isCurrentOperation(generation)) return;
      widget.onSearchAvailabilityChanged?.call(true);
      _performSearch(request);
    });
  }

  bool _isCurrentOperation(int generation) =>
      mounted &&
      _active &&
      widget.active &&
      generation == _searchOperationGeneration;

  void _invalidateSearch({required bool notify}) {
    _active = false;
    ++_searchOperationGeneration;
    _operationCancelToken?.cancel();
    _retryingFailedSites = false;
    _provider.setSearching(false, notify: notify);
    _provider.setSearchProgress(null, notify: notify);
  }

  /// Leave aggregate results while allowing an existing download batch to finish.
  void leaveAggregate() {
    _invalidateSearch(notify: true);
    cancelSelection();
    widget.onSearchAvailabilityChanged?.call(true);
  }

  void cancelSelection() => _onCancelSelection();

  @override
  void dispose() {
    _invalidateSearch(notify: false);
    _listController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showCoverSetting = context.select<DisplaySettingsManager, bool>(
      (settings) => settings.showCoverImages,
    );
    return Consumer<AggregateSearchProvider>(
      builder: (context, provider, child) => Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      key: const ValueKey('aggregate-search-summary'),
                      onTap: _retryingFailedSites
                          ? null
                          : widget.onSearchRequested,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$_strategyName · ${_committedKeyword.isEmpty ? '最新种子' : _committedKeyword}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            Text(
                              '${provider.filteredResults.length} 条结果',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('aggregate-search-exit'),
                    onPressed: widget.onExitRequested,
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('返回当前站点'),
                  ),
                ],
              ),
            ),
            ClipRect(
              child: Align(
                key: const ValueKey('aggregate-search-filter-visibility'),
                alignment: Alignment.bottomCenter,
                heightFactor: _headerProgress,
                child: Opacity(
                  opacity: _headerProgress,
                  child: Row(
                    key: const ValueKey('aggregate-search-filters'),
                    children: [
                      Expanded(
                        child: TagFilterBar(
                          includedTags: provider.includedTags,
                          excludedTags: provider.excludedTags,
                          onIncludedChanged: provider.setIncludedTags,
                          onExcludedChanged: provider.setExcludedTags,
                          padding: const EdgeInsets.fromLTRB(8, 4, 0, 4),
                        ),
                      ),
                      _buildSortButton(provider),
                    ],
                  ),
                ),
              ),
            ),
            if (provider.searchErrors.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: _AggregateSearchErrorBanner(
                  errorCount: provider.searchErrors.length,
                  retrying: _retryingFailedSites,
                  onTap: _retryingFailedSites ? null : _showSearchErrorsSheet,
                ),
              ),
            if (provider.searching)
              Padding(
                key: const ValueKey('aggregate-search-progress'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            provider.searchProgress == null
                                ? '正在搜索...'
                                : '正在搜索 ${provider.searchProgress!.completedSites}/${provider.searchProgress!.totalSites} 个站点',
                          ),
                        ),
                        TextButton.icon(
                          onPressed: provider.cancelSearch,
                          icon: const Icon(Icons.stop, size: 16),
                          label: const Text('停止'),
                        ),
                      ],
                    ),
                    LinearProgressIndicator(
                      value: provider.searchProgress?.progress,
                    ),
                  ],
                ),
              ),
            if (_batchProgress != null) _buildBatchProgressCard(),
            Expanded(
              child: provider.filteredResults.isEmpty && !provider.searching
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.search,
                            size: 64,
                            color: Theme.of(context).colorScheme.outline,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            provider.searchResults.isEmpty
                                ? '没有找到符合条件的种子'
                                : '当前筛选下暂无结果',
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.outline,
                                ),
                          ),
                        ],
                      ),
                    )
                  : Stack(
                      children: [
                        ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context)
                              .copyWith(scrollbars: false),
                          child: Listener(
                            onPointerMove: _onPointerMove,
                            onPointerUp: _onPointerUp,
                            child: ListView.builder(
                              key: _listKey,
                              controller: _listController,
                              padding: const EdgeInsets.only(bottom: 88),
                              itemCount: provider.filteredResults.length,
                              itemBuilder: (context, index) {
                                final item = provider.filteredResults[index];
                                final site = context
                                    .read<StorageService>()
                                    .siteConfigsCache
                                    ?.where((site) => site.id == item.siteId)
                                    .firstOrNull;
                                // final Color siteColor = _colorForSite(item.siteId);
                                return Container(
                                  key: ValueKey(item.identity),
                                  padding: EdgeInsets.zero,
                                  child: MetaData(
                                    metaData: index,
                                    behavior: HitTestBehavior.translucent,
                                    child: RepaintBoundary(
                                      child: TorrentListItem(
                                        torrent: item.torrent,
                                        currentSite: site,
                                        isSelected: _selectedItems.contains(
                                          item.identity,
                                        ),
                                        isSelectionMode: _isSelectionMode,
                                        isAggregateMode: true,
                                        siteName: item.siteName,
                                        showCoverSetting: showCoverSetting,
                                        batchOperationType:
                                            _batchProgress?.actionType,
                                        batchItemState: _batchItemStateFor(
                                          item.identity,
                                        ),
                                        batchErrorMessage: _batchItemErrorFor(
                                          item.identity,
                                        ),
                                        onRetryBatchAction:
                                            _buildRetryCallbackForItem(item),
                                        onCoverTap: (data) =>
                                            _openCoverGallery(index, data),
                                        suspendImageLoading: _isFastScrolling,
                                        onTap: _isSelectionMode
                                            ? () => _onToggleSelection(
                                                item,
                                                index,
                                              )
                                            : () => _onTorrentTap(item),
                                        onLongPress: () =>
                                            _onLongPress(item, index),
                                        onDownload:
                                            _isBatchActionRunning(
                                              BatchOperationType.download,
                                            )
                                            ? null
                                            : () => _showDownloadDialog(item),
                                        onToggleCollection: () =>
                                            _onToggleCollection(item),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        if (provider.filteredResults.isNotEmpty)
                          Positioned.fill(
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final totalHeight = constraints.maxHeight;
                                final results = provider.filteredResults;
                                final counts = <String, int>{};
                                final names = <String, String>{};
                                for (var i = 0; i < results.length; i++) {
                                  final id = results[i].siteId;
                                  counts[id] = (counts[id] ?? 0) + 1;
                                  names[id] = results[i].siteName;
                                }
                                final siteIds = counts.keys.toList();
                                final totalCount = results.length;
                                double acc = 0;
                                final sections = <_SiteSection>[];
                                final firstIndex = <String, int>{};
                                for (var i = 0; i < results.length; i++) {
                                  final id = results[i].siteId;
                                  firstIndex[id] ??= i;
                                }
                                for (final id in siteIds) {
                                  final ratio = (counts[id]! / totalCount);
                                  final extent = totalHeight * ratio;
                                  sections.add(
                                    _SiteSection(
                                      siteId: id,
                                      siteName: names[id] ?? id,
                                      color: _colorForSite(id),
                                      start: acc,
                                      extent: extent,
                                      firstIndex: firstIndex[id] ?? 0,
                                    ),
                                  );
                                  acc += extent;
                                }
                                return _AggregateSearchScrollbar(
                                  controller: _listController,
                                  sections: sections,
                                  onFastScrollingChanged: _setFastScrolling,
                                );
                              },
                            ),
                          ),
                      ],
                    ),
            ),

            // 选择模式下的操作栏
            if (_isSelectionMode)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context).dividerColor,
                      width: 1,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: _isBatchRunning ? null : _onCancelSelection,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 0),
                          textStyle: const TextStyle(fontSize: 13),
                          side: BorderSide(
                            color: Theme.of(context).colorScheme.outline,
                            width: 1.0,
                          ),
                        ),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton(
                        onPressed: _isBatchRunning
                            ? null
                            : () {
                                if (_selectedItems.length ==
                                    provider.filteredResults.length) {
                                  setState(() => _selectedItems.clear());
                                } else {
                                  setState(() {
                                    _selectedItems.addAll(
                                      provider.filteredResults.map(
                                        (e) => e.identity,
                                      ),
                                    );
                                  });
                                }
                              },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 0),
                          textStyle: const TextStyle(fontSize: 13),
                          side: BorderSide(
                            color: Theme.of(context).colorScheme.outline,
                            width: 1.0,
                          ),
                        ),
                        child: Text(
                          _selectedItems.length ==
                                  provider.filteredResults.length
                              ? '全不选'
                              : '全选',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: !_isBatchRunning && _selectedItems.isNotEmpty
                            ? _onBatchDownload
                            : null,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 0),
                          textStyle: const TextStyle(fontSize: 13),
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .primary,
                          foregroundColor: Theme.of(context)
                              .colorScheme
                              .onPrimary,
                        ),
                        child: Text('下载 (${_selectedItems.length})'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSortButton(AggregateSearchProvider provider) {
    const labels = {
      'none': '默认排序',
      'time': '按时间排序',
      'size': '按大小排序',
      'upload': '按上传量排序',
      'download': '按下载量排序',
    };
    return PopupMenuButton<String>(
      tooltip: '排序',
      icon: Icon(
        Icons.sort,
        color: provider.sortBy == 'none'
            ? null
            : Theme.of(context).colorScheme.primary,
      ),
      enabled: !provider.searching && !_retryingFailedSites,
      onSelected: (value) {
        if (value == provider.sortBy) {
          provider.setSortAscending(!provider.sortAscending);
        } else {
          provider.setSortBy(value);
          provider.setSortAscending(false);
        }
        _resortCurrentResults();
      },
      itemBuilder: (context) => [
        for (final entry in labels.entries)
          PopupMenuItem(
            value: entry.key,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: PigeonSortOption(
              selected: provider.sortBy == entry.key,
              label: entry.value,
              icon: entry.key == 'none'
                  ? Icons.clear
                  : provider.sortBy == entry.key && provider.sortAscending
                  ? Icons.arrow_upward
                  : Icons.arrow_downward,
            ),
          ),
      ],
    );
  }

  /// 应用排序到搜索结果
  List<AggregateSearchResultItem> _applySorting(
    List<AggregateSearchResultItem> items,
    String sortBy,
    bool sortAscending,
  ) {
    if (sortBy == 'none' || items.isEmpty) {
      return List.from(items);
    }

    final sortedItems = List<AggregateSearchResultItem>.from(items);

    switch (sortBy) {
      case 'time':
        sortedItems.sort((a, b) {
          final comparison = a.torrent.createdDate.compareTo(
            b.torrent.createdDate,
          );
          return sortAscending ? comparison : -comparison;
        });
        break;
      case 'size':
        // 按文件大小排序
        sortedItems.sort((a, b) {
          final comparison = a.torrent.sizeBytes.compareTo(b.torrent.sizeBytes);
          return sortAscending ? comparison : -comparison;
        });
        break;
      case 'seeders':
      case 'upload':
        // 按做种数排序（与 app.dart 的“上传量”一致，使用 seeders）
        sortedItems.sort((a, b) {
          final comparison = a.torrent.seeders.compareTo(b.torrent.seeders);
          return sortAscending ? comparison : -comparison;
        });
        break;
      case 'download':
        // 按下载量排序（使用 leechers）
        sortedItems.sort((a, b) {
          final comparison = a.torrent.leechers.compareTo(b.torrent.leechers);
          return sortAscending ? comparison : -comparison;
        });
        break;
    }

    return sortedItems;
  }

  /// 重新排序当前搜索结果
  void _resortCurrentResults() {
    final provider = Provider.of<AggregateSearchProvider>(
      context,
      listen: false,
    );
    if (provider.searchResults.isNotEmpty) {
      final sortedResults = _applySorting(
        provider.searchResults,
        provider.sortBy,
        provider.sortAscending,
      );
      provider.setSearchResults(sortedResults);
    }
  }

  Future<void> _showSearchErrorsSheet() async {
    if (_retryingFailedSites) return;

    final provider = Provider.of<AggregateSearchProvider>(
      context,
      listen: false,
    );
    final errors = Map<String, String>.from(provider.searchErrors);
    if (errors.isEmpty) return;

    final siteConfigs = Provider.of<StorageService>(
      context,
      listen: false,
    ).loadSiteConfigs();

    final shouldRetry = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) =>
          _AggregateSearchErrorSheet(errors: errors, siteConfigs: siteConfigs),
    );

    if (shouldRetry == true && mounted && _active && widget.active) {
      await _retryFailedSites(errors.keys.toSet());
    }
  }

  Future<void> _retryFailedSites(Set<String> siteIds) async {
    if (_retryingFailedSites || siteIds.isEmpty || !_active || !widget.active) {
      return;
    }

    final provider = Provider.of<AggregateSearchProvider>(
      context,
      listen: false,
    );
    _operationCancelToken?.cancel();
    final operationGeneration = ++_searchOperationGeneration;
    _operationCancelToken = AggregateSearchCancelToken();
    final sortBy = provider.sortBy;
    final sortAscending = provider.sortAscending;
    final streamResults = sortBy == 'none';
    setState(() {
      _retryingFailedSites = true;
    });
    widget.onSearchAvailabilityChanged?.call(false);

    try {
      final result =
          await (widget.searchService ?? AggregateSearchService.instance)
              .performAggregateSearch(
                keyword: _committedKeyword,
                configId: _committedStrategy,
                maxResultsPerSite: 50,
                targetSiteIds: siteIds,
                cancelToken: _operationCancelToken,
                onProgress: (_) {},
                onSiteResults: streamResults
                    ? (items) {
                        if (!mounted ||
                            !_isCurrentOperation(operationGeneration)) {
                          return;
                        }
                        provider.mergeSearchResults(items);
                      }
                    : null,
              );
      if (!mounted || !_isCurrentOperation(operationGeneration)) {
        return;
      }

      provider.mergeRetriedSearchResult(
        retriedSiteIds: siteIds,
        items: result.items,
        errors: result.errors,
      );
      provider.setSearchResults(
        _applySorting(provider.searchResults, sortBy, sortAscending),
      );

      final recoveredCount = siteIds.length - result.errors.length;
      final message = result.errors.isEmpty
          ? '已恢复 ${siteIds.length} 个站点'
          : '重试完成：$recoveredCount 个站点恢复，${result.errors.length} 个仍未响应';
      if (result.errors.isEmpty) {
        NotificationHelper.showSuccess(context, message);
      } else {
        NotificationHelper.showWarning(context, message);
      }
    } catch (e) {
      if (mounted && _isCurrentOperation(operationGeneration)) {
        NotificationHelper.showError(context, '重试失败站点失败：$e');
      }
    } finally {
      if (mounted && _isCurrentOperation(operationGeneration)) {
        setState(() {
          _retryingFailedSites = false;
        });
        widget.onSearchAvailabilityChanged?.call(true);
      }
    }
  }

  static String _shortErrorReason(String error) {
    final normalized = error
        .replaceFirst(RegExp(r'^(Exception|Error):\s*'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.contains('超时') ||
        normalized.toLowerCase().contains('timeout')) {
      return '连接超时';
    }
    return normalized.isEmpty ? '搜索失败' : normalized;
  }

  void _performSearch(HomeSearchRequest request) async {
    if (!_active || !widget.active) return;
    final provider = _provider;
    final strategyId = request.strategyId;
    if (strategyId == null || strategyId.isEmpty) {
      NotificationHelper.showWarning(context, '请选择搜索策略');
      return;
    }
    _committedKeyword = request.keyword.trim();
    _committedStrategy = strategyId;
    _strategyName =
        provider.searchConfigs
            .where((config) => config.id == strategyId)
            .firstOrNull
            ?.name ??
        strategyId;
    _retryingFailedSites = false;
    cancelSelection();
    widget.onSearchAvailabilityChanged?.call(true);
    provider.setSelectedStrategy(strategyId);
    provider.setSearchKeyword(_committedKeyword);

    if (provider.searching) {
      provider.cancelSearch();
    }
    final operationGeneration = ++_searchOperationGeneration;
    final sortBy = provider.sortBy;
    final sortAscending = provider.sortAscending;
    final streamResults = sortBy == 'none';

    provider.createCancelToken();
    _operationCancelToken = provider.cancelToken;
    provider.setSearching(true);
    provider.setSearchResults([]);
    provider.setSearchErrors({});
    provider.setSearchProgress(null);

    try {
      final result =
          await (widget.searchService ?? AggregateSearchService.instance)
              .performAggregateSearch(
                keyword: _committedKeyword,
                configId: _committedStrategy,
                maxResultsPerSite: 50,
                onProgress: (progress) {
                  if (mounted && _isCurrentOperation(operationGeneration)) {
                    provider.setSearchProgress(progress);
                  }
                },
                cancelToken: provider.cancelToken,
                onSiteResults: streamResults
                    ? (items) {
                        if (!mounted ||
                            !_isCurrentOperation(operationGeneration)) {
                          return;
                        }
                        provider.mergeSearchResults(items);
                      }
                    : null,
              );

      if (mounted && _isCurrentOperation(operationGeneration)) {
        final sortedResults = _applySorting(
          result.items,
          sortBy,
          sortAscending,
        );
        provider.setSearchResults(sortedResults);
        provider.setSearchErrors(result.errors);
        provider.setSearching(false);
        provider.setSearchProgress(null);

        // 显示搜索结果摘要
        final message = provider.cancelled
            ? '已停止搜索：当前返回 ${result.items.length} 条结果，完成 ${result.successSites}/${result.totalSites} 个站点'
            : '搜索完成：共找到 ${result.items.length} 条结果，成功搜索 ${result.successSites}/${result.totalSites} 个站点';
        NotificationHelper.showInfo(context, message);
      }
    } catch (e) {
      if (mounted && _isCurrentOperation(operationGeneration)) {
        provider.setSearching(false);
        provider.setSearchProgress(null);
        NotificationHelper.showError(context, '搜索失败：$e');
      }
    }
  }

  /// 打开封面画廊查看器，可左右翻页并联动滚动列表。
  void _openCoverGallery(int listIndex, Uint8List? initialImageData) {
    final provider = Provider.of<AggregateSearchProvider>(
      context,
      listen: false,
    );
    final items = provider.filteredResults;
    if (listIndex < 0 || listIndex >= items.length) return;
    if (items[listIndex].torrent.cover.isEmpty) return;

    // 列表数据只追加，已有下标稳定，每次调用重算即可响应数据变化
    List<int> computeCoverIndices() => [
      for (var i = 0; i < items.length; i++)
        if (items[i].torrent.cover.isNotEmpty) i,
    ];
    final coverIndices = computeCoverIndices();
    final initialPosition = coverIndices.indexOf(listIndex);
    if (initialPosition == -1) return;

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (dialogContext) {
        int? resolveItemIndex(int position) {
          final indices = computeCoverIndices();
          if (position < 0 || position >= indices.length) return null;
          final i = indices[position];
          return i < items.length ? i : null;
        }

        return TorrentCoverGalleryViewer(
          itemCount: () => computeCoverIndices().length,
          initialIndex: initialPosition,
          initialImageData: initialImageData,
          actionsFor: (position) {
            final indices = computeCoverIndices();
            if (position < 0 || position >= indices.length) return null;
            final item = items[indices[position]];
            final site = context
                .read<StorageService>()
                .siteConfigsCache
                ?.where((site) => site.id == item.siteId)
                .firstOrNull;
            return TorrentCoverActions(
              supportsCollection: site?.features.supportCollection ?? true,
              collected: item.torrent.collection,
              supportsDownload: site?.features.supportDownload ?? true,
              onCollection: () => _onToggleCollection(item),
              onDownload: _isBatchActionRunning(BatchOperationType.download)
                  ? null
                  : () => _showDownloadDialog(item),
            );
          },
          titleFor: (position) {
            final i = resolveItemIndex(position);
            return i != null ? items[i].torrent.name : '';
          },
          subtitleFor: (position) {
            final i = resolveItemIndex(position);
            return i != null ? items[i].torrent.smallDescr : '';
          },
          loadCover: (position) async {
            final indices = computeCoverIndices();
            final i = (position >= 0 && position < indices.length)
                ? indices[position]
                : null;
            if (i == null || i >= items.length) return null;
            final item = items[i];
            if (item.torrent.cover.isEmpty) return null;
            SiteConfig? siteConfig;
            try {
              final storage = Provider.of<StorageService>(
                context,
                listen: false,
              );
              final sites = storage.siteConfigsCache ?? [];
              for (final s in sites) {
                if (s.id == item.siteId) {
                  siteConfig = s;
                  break;
                }
              }
            } catch (_) {}
            try {
              final response = await ImageHttpClient.instance.fetchImage(
                item.torrent.cover,
                siteBaseUrl: siteConfig?.baseUrl,
                siteCookie: siteConfig?.cookie,
              );
              return response.data == null
                  ? null
                  : Uint8List.fromList(response.data!);
            } catch (_) {
              return null;
            }
          },
          onPageChanged: (position) {
            final indices = computeCoverIndices();
            if (position < 0 || position >= indices.length) return;
            final i = indices[position];
            if (i < items.length) {
              _listScroller.scrollToIndex(i);
            }
          },
        );
      },
    );
  }

  Future<void> _onTorrentTap(AggregateSearchResultItem item) async {
    try {
      // 1. 获取种子所属站点的配置
      final storage = Provider.of<StorageService>(context, listen: false);
      final allSites = await storage.loadSiteConfigs(includeApiKeys: true);
      final siteConfig = allSites.firstWhere(
        (site) => site.id == item.siteId,
        orElse: () => throw Exception('找不到站点配置: ${item.siteId}'),
      );

      // 2. 获取下载器客户端配置
      final downloaderConfigsData = await storage.loadDownloaderConfigs();
      final downloaderConfigs = downloaderConfigsData.map((configMap) {
        return DownloaderConfig.fromJson(configMap);
      }).toList();

      // 4. 跳转到详情页面
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => TorrentDetailPage(
            torrentItem: item.torrent,
            siteFeatures: siteConfig.features,
            downloaderConfigs: downloaderConfigs,
            siteConfig: siteConfig, // 传入站点配置
          ),
        ),
      );

      // 从详情页返回后，刷新列表页状态以确保收藏状态同步
      if (mounted) {
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        NotificationHelper.showError(context, '打开详情失败: $e');
      }
    }
  }

  Future<void> _showDownloadDialog(AggregateSearchResultItem item) async {
    SiteConfig? siteConfig;
    try {
      // 1. 获取种子所属站点的配置
      final storage = Provider.of<StorageService>(context, listen: false);
      final allSites = await storage.loadSiteConfigs(includeApiKeys: true);
      final source = allSites.firstWhere(
        (site) => site.id == item.siteId,
        orElse: () => throw Exception('找不到站点配置: ${item.siteId}'),
      );

      siteConfig = source;
      final siteType = source.siteType;
      final confirmed = await confirmSingleDownload(
        deferUrl: siteType == SiteType.piggo,
        resolveUrl: () => ApiService.instance.genDlToken(
          id: item.torrent.id,
          url: item.torrent.downloadUrl,
          siteConfig: source,
        ),
        confirm: (previewUrl) async {
          if (!mounted) return null;
          return TorrentDownloadDialog(
            torrentName: item.torrent.name,
            downloadUrl: previewUrl,
            includesPigGo: siteType == SiteType.piggo,
            isGazelleSite: siteType.supportsGazelleDownloadToken,
          ).show(context);
        },
      );

      if (!mounted) return;
      await dispatchSingleDownload(
        confirmed: confirmed,
        saveLocal: (url) async {
          final savedPath = await LocalDownloadService.instance
              .downloadAndSaveTorrent(
                downloadUrl: url,
                torrentName: item.torrent.name,
                siteConfig: source,
              );
          if (mounted && savedPath != null) {
            NotificationHelper.showSuccess(context, '种子文件已保存到: $savedPath');
          }
        },
        enqueueRemote: (url, options) async {
          var finalUrl = url;
          if (siteType.supportsGazelleDownloadToken &&
              options['useToken'] == true &&
              !finalUrl.contains('usetoken=1')) {
            finalUrl += '&usetoken=1';
          }
          await _onTorrentDownload(
            item,
            options['clientConfig'] as DownloaderConfig,
            options['password'] as String,
            finalUrl,
            options['category'] as String?,
            options['tags'] as List<String>?,
            options['savePath'] as String?,
            options['autoTMM'] as bool?,
            options['startPaused'] as bool?,
            source,
          );
        },
      );
    } catch (e) {
      if (mounted) {
        if (e.toString().contains('NEED_PURCHASE')) {
          showDialog(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('需要购买'),
              content: const Text('该种子为付费种子且您尚未购买，请先前往网页端购买后再下载。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  style: TextButton.styleFrom(
                    side: BorderSide(
                      color: Theme.of(dialogContext).colorScheme.outline,
                      width: 1.0,
                    ),
                  ),
                  child: const Text('取消'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(dialogContext);
                    String purchaseUrl =
                        'https://rousi.pro/torrent/${item.torrent.id}';
                    if (siteConfig != null) {
                      var base = siteConfig.baseUrl;
                      if (!base.endsWith('/')) {
                        base = '$base/';
                      }
                      purchaseUrl = '${base}torrent/${item.torrent.id}';
                    }
                    if (mounted) {
                      await UrlLauncherHelper.launchBrowser(
                        context,
                        purchaseUrl,
                      );
                    }
                  },
                  child: const Text('前往购买'),
                ),
              ],
            ),
          );
        } else {
          NotificationHelper.showError(context, '下载失败: $e');
        }
      }
    }
  }

  Future<void> _onTorrentDownload(
    AggregateSearchResultItem item,
    DownloaderConfig clientConfig,
    String password,
    String url,
    String? category,
    List<String>? tags,
    String? savePath,
    bool? autoTMM,
    bool? startPaused,
    SiteConfig siteConfig,
  ) async {
    try {
      // 使用统一的下载器服务
      await DownloaderService.instance.addTask(
        config: clientConfig,
        password: password,
        params: AddTaskParams(
          url: url,
          category: category,
          tags: tags,
          savePath: savePath,
          autoTMM: autoTMM,
          startPaused: startPaused,
        ),
        siteConfig: siteConfig,
      );

      if (mounted) {
        NotificationHelper.showSuccess(
          context,
          '已成功发送"${item.torrent.name}"到 ${clientConfig.name}',
        );
      }
    } catch (e) {
      if (mounted) {
        NotificationHelper.showError(context, '下载失败: $e');
      }
    }
  }

  BatchItemState _batchItemStateFor(String itemId) {
    return _batchItemStates[itemId] ?? BatchItemState.idle;
  }

  String? _batchItemErrorFor(String itemId) {
    return _batchItemErrors[itemId];
  }

  bool get _isBatchRunning => _batchProgress?.isRunning ?? false;

  bool _isBatchActionRunning(BatchOperationType actionType) {
    return _isBatchRunning && _batchProgress?.actionType == actionType;
  }

  void _closeBatchProgress() {
    if (!mounted || _isBatchRunning) return;
    setState(() {
      _batchProgress = null;
      _batchTrackedItems.clear();
      _batchItemStates.clear();
      _batchItemErrors.clear();
    });
  }

  BatchProgressState<AggregateSearchResultItem> _buildBatchProgressState({
    required BatchOperationType actionType,
    required bool isRunning,
    required int runTotalCount,
    required int runCompletedCount,
    String? currentItemName,
    BatchRetryContext? retryableContext,
  }) {
    return buildBatchProgressState<AggregateSearchResultItem>(
      actionType: actionType,
      isRunning: isRunning,
      runTotalCount: runTotalCount,
      runCompletedCount: runCompletedCount,
      itemStates: _batchItemStates,
      itemErrors: _batchItemErrors,
      trackedItems: _batchTrackedItems,
      itemNameOf: (item) => item.torrent.name,
      currentItemName: currentItemName,
      retryableContext: retryableContext,
    );
  }

  Future<Map<String, SiteConfig>> _loadSitesById() async {
    final storage = Provider.of<StorageService>(context, listen: false);
    final allSites = await storage.loadSiteConfigs(includeApiKeys: true);
    return {for (final site in allSites) site.id: site};
  }

  Future<void> _enqueueAggregateDownload(
    AggregateSearchResultItem item,
    BatchDownloadContext downloadContext,
  ) async {
    final sitesById = downloadContext.sitesById ?? await _loadSitesById();
    final siteConfig = sitesById[item.siteId];
    if (siteConfig == null) {
      throw Exception('找不到站点配置: ${item.siteId}');
    }

    var url = await ApiService.instance.genDlToken(
      id: item.torrent.id,
      url: item.torrent.downloadUrl,
      siteConfig: siteConfig,
    );

    // 远程下载器模式
    if (siteConfig.siteType.supportsGazelleDownloadToken &&
        downloadContext.useToken == true &&
        !url.contains('usetoken=1')) {
      url += '&usetoken=1';
    }

    await DownloaderService.instance.addTask(
      config: downloadContext.clientConfig!,
      password: downloadContext.password!,
      params: AddTaskParams(
        url: url,
        category: downloadContext.category,
        tags: downloadContext.tags.isEmpty ? null : downloadContext.tags,
        savePath: downloadContext.savePath,
        autoTMM: downloadContext.autoTMM,
        startPaused: downloadContext.startPaused,
      ),
      siteConfig: siteConfig,
    );
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_isDraggingSelection && mounted) {
      setState(() {
        _isDraggingSelection = false;
        _dragStartIndex = null;
      });
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_isDraggingSelection || _dragStartIndex == null || !mounted) return;

    final RenderBox? box =
        _listKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;

    final result = BoxHitTestResult();
    box.hitTest(result, position: box.globalToLocal(event.position));

    int? currentIndex;
    for (final hit in result.path) {
      if (hit.target is RenderMetaData) {
        final metaData = (hit.target as RenderMetaData).metaData;
        if (metaData is int) {
          currentIndex = metaData;
          break;
        }
      }
    }

    if (currentIndex != null) {
      final minIndex = math.min(_dragStartIndex!, currentIndex);
      final maxIndex = math.max(_dragStartIndex!, currentIndex);

      final newSelection = Set<String>.from(_preDragSelectedItems);
      final provider = Provider.of<AggregateSearchProvider>(
        context,
        listen: false,
      );
      final filteredResults = provider.filteredResults;
      for (int i = minIndex; i <= maxIndex; i++) {
        if (i >= 0 && i < filteredResults.length) {
          newSelection.add(filteredResults[i].identity);
        }
      }

      setState(() {
        _selectedItems.clear();
        _selectedItems.addAll(newSelection);
        _lastSelectedIndex = currentIndex;
      });

      // Auto-scrolling logic inside list area
      if (_listController.hasClients) {
        final localY = box.globalToLocal(event.position).dy;
        if (localY < 50) {
          _listController.position.moveTo(_listController.offset - 15);
        } else if (localY > box.size.height - 50) {
          _listController.position.moveTo(_listController.offset + 15);
        }
      }
    }
  }

  // 长按触发选中模式
  void _onLongPress(AggregateSearchResultItem item, int index) {
    if (mounted) {
      // 使用 Flutter 内置的触觉反馈，提供原生的震动体验
      HapticFeedback.mediumImpact();
      setState(() {
        if (!_isSelectionMode) {
          _isSelectionMode = true;
          _selectedItems.add(item.identity);
        }
        _isDraggingSelection = true;
        _dragStartIndex = index;
        _preDragSelectedItems = Set<String>.from(_selectedItems);
      });
      widget.onSelectionModeChanged?.call(_isSelectionMode);
    }
  }

  // 切换选中状态
  void _onToggleSelection(AggregateSearchResultItem item, int index) {
    if (mounted) {
      final isShiftPressed =
          HardwareKeyboard.instance.logicalKeysPressed.contains(
            LogicalKeyboardKey.shiftLeft,
          ) ||
          HardwareKeyboard.instance.logicalKeysPressed.contains(
            LogicalKeyboardKey.shiftRight,
          );

      setState(() {
        if (isShiftPressed && _lastSelectedIndex != null) {
          final minIndex = math.min(_lastSelectedIndex!, index);
          final maxIndex = math.max(_lastSelectedIndex!, index);

          final isSelecting = !_selectedItems.contains(item.identity);
          final provider = Provider.of<AggregateSearchProvider>(
            context,
            listen: false,
          );
          final filteredResults = provider.filteredResults;

          for (int i = minIndex; i <= maxIndex; i++) {
            if (i >= 0 && i < filteredResults.length) {
              final targetItem = filteredResults[i];
              if (isSelecting) {
                _selectedItems.add(targetItem.identity);
              } else {
                _selectedItems.remove(targetItem.identity);
              }
            }
          }
        } else {
          if (_selectedItems.contains(item.identity)) {
            _selectedItems.remove(item.identity);
            if (_selectedItems.isEmpty) {
              _isSelectionMode = false;
            }
          } else {
            _selectedItems.add(item.identity);
          }
        }
        _lastSelectedIndex = index;
      });
      widget.onSelectionModeChanged?.call(_isSelectionMode);
    }
  }

  // 批量下载
  Future<void> _onBatchDownload() async {
    if (_selectedItems.isEmpty || _isBatchRunning) return;

    final provider = Provider.of<AggregateSearchProvider>(
      context,
      listen: false,
    );
    final selectedItems = provider.searchResults
        .where((item) => _selectedItems.contains(item.identity))
        .toList();

    final storage = Provider.of<StorageService>(context, listen: false);
    final allSites = await storage.loadSiteConfigs(includeApiKeys: true);
    if (!mounted) return;

    final sitesById = {for (final site in allSites) site.id: site};
    final hasGazelle = selectedItems.any(
      (item) =>
          sitesById[item.siteId]?.siteType.supportsGazelleDownloadToken == true,
    );

    // 显示批量下载设置对话框
    final result = await TorrentDownloadDialog(
      itemCount: selectedItems.length,
      includesPigGo: selectedItems.any(
        (item) => sitesById[item.siteId]?.siteType == SiteType.piggo,
      ),
      isGazelleSite: hasGazelle,
    ).show(context);

    if (result == null) return; // 用户取消了

    _onCancelSelection(); // 取消选择模式

    // 判断下载模式
    final downloadToLocal = result['downloadToLocal'] as bool? ?? false;

    if (downloadToLocal) {
      // 本地下载模式
      unawaited(_performBatchLocalDownload(selectedItems, sitesById));
    } else {
      // 远程下载器模式
      final downloadContext = BatchDownloadContext(
        downloadToLocal: false,
        clientConfig: result['clientConfig'] as DownloaderConfig,
        password: result['password'] as String,
        category: result['category'] as String?,
        tags: result['tags'] as List<String>? ?? const [],
        savePath: result['savePath'] as String?,
        autoTMM: result['autoTMM'] as bool?,
        startPaused: result['startPaused'] as bool?,
        useToken: result['useToken'] as bool?,
        sitesById: sitesById,
      );

      unawaited(_performBatchDownload(selectedItems, downloadContext));
    }
  }

  Future<void> _performBatchDownload(
    List<AggregateSearchResultItem> items,
    BatchDownloadContext downloadContext,
  ) async {
    await _runBatchDownloadOperation(
      items: items,
      downloadContext: downloadContext,
      preserveExistingState: false,
    );
  }

  Future<void> _performBatchLocalDownload(
    List<AggregateSearchResultItem> items,
    Map<String, SiteConfig> sitesById,
  ) async {
    if (items.isEmpty) return;

    if (mounted) {
      setState(() {
        _batchTrackedItems.clear();
        _batchItemStates.clear();
        _batchItemErrors.clear();
        for (final item in items) {
          _batchTrackedItems[item.identity] = item;
          _batchItemStates[item.identity] = BatchItemState.idle;
          _batchItemErrors.remove(item.identity);
        }
        _batchProgress = _buildBatchProgressState(
          actionType: BatchOperationType.download,
          isRunning: true,
          runTotalCount: items.length,
          runCompletedCount: 0,
        );
      });
    }

    // 构建下载项列表
    final downloadItems = <TorrentDownloadItem>[];
    for (final item in items) {
      final siteConfig = sitesById[item.siteId];
      if (siteConfig == null) {
        if (mounted) {
          setState(() {
            _batchItemStates[item.identity] = BatchItemState.failed;
            _batchItemErrors[item.identity] = '找不到站点配置';
          });
        }
        continue;
      }

      try {
        var url = await ApiService.instance.genDlToken(
          id: item.torrent.id,
          url: item.torrent.downloadUrl,
          siteConfig: siteConfig,
        );
        downloadItems.add(
          TorrentDownloadItem(
            id: item.identity,
            downloadUrl: url,
            torrentName: item.torrent.name,
            siteConfig: siteConfig,
          ),
        );
      } catch (e) {
        if (mounted) {
          setState(() {
            _batchItemStates[item.identity] = BatchItemState.failed;
            _batchItemErrors[item.identity] = '获取下载链接失败: $e';
          });
        }
      }
    }

    // 批量下载到本地
    try {
      final result = await LocalDownloadService.instance.batchDownloadAndSave(
        items: downloadItems,
        onProgress: (current, total, currentName) {
          if (mounted) {
            setState(() {
              _batchProgress = _buildBatchProgressState(
                actionType: BatchOperationType.download,
                isRunning: true,
                runTotalCount: items.length,
                runCompletedCount: current,
                currentItemName: currentName,
              );
            });
          }
        },
      );

      if (mounted) {
        setState(() {
          for (final failure in result.failedItems) {
            final itemId = failure.itemId;
            if (itemId != null) {
              _batchItemStates[itemId] = BatchItemState.failed;
              _batchItemErrors[itemId] = failure.error;
            }
          }
          _batchProgress = _buildBatchProgressState(
            actionType: BatchOperationType.download,
            isRunning: false,
            runTotalCount: items.length,
            runCompletedCount: items.length,
          );
        });

        if (result.displayPath != null) {
          NotificationHelper.showSuccess(
            context,
            result.usedZipFallback
                ? '批量下载完成，已保存到: ${result.displayPath}'
                : '已保存 ${result.savedCount} 个种子文件到 ${result.displayPath}',
            duration: const Duration(seconds: 3),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _batchProgress = _buildBatchProgressState(
            actionType: BatchOperationType.download,
            isRunning: false,
            runTotalCount: items.length,
            runCompletedCount: items.length,
          );
        });
        NotificationHelper.showError(
          context,
          '批量下载失败: $e',
          duration: const Duration(seconds: 3),
        );
      }
    }
  }

  Future<void> _runBatchDownloadOperation({
    required List<AggregateSearchResultItem> items,
    required BatchDownloadContext downloadContext,
    required bool preserveExistingState,
  }) async {
    if (items.isEmpty || _isBatchRunning) return;
    final effectiveContext = downloadContext.sitesById == null
        ? downloadContext.copyWith(sitesById: await _loadSitesById())
        : downloadContext;

    if (mounted) {
      setState(() {
        if (!preserveExistingState) {
          _batchTrackedItems.clear();
          _batchItemStates.clear();
          _batchItemErrors.clear();
        }
        for (final item in items) {
          _batchTrackedItems[item.identity] = item;
          _batchItemStates[item.identity] = BatchItemState.idle;
          _batchItemErrors.remove(item.identity);
        }
        _batchProgress = _buildBatchProgressState(
          actionType: BatchOperationType.download,
          isRunning: true,
          runTotalCount: items.length,
          runCompletedCount: 0,
          retryableContext: effectiveContext,
        );
      });
    }

    for (int index = 0; index < items.length; index++) {
      final item = items[index];

      if (mounted) {
        setState(() {
          _batchItemStates[item.identity] = BatchItemState.running;
          _batchItemErrors.remove(item.identity);
          _batchProgress = _buildBatchProgressState(
            actionType: BatchOperationType.download,
            isRunning: true,
            runTotalCount: items.length,
            runCompletedCount: index,
            currentItemName: item.torrent.name,
            retryableContext: effectiveContext,
          );
        });
      }

      try {
        await _enqueueAggregateDownload(item, effectiveContext);
        if (mounted) {
          setState(() {
            _batchItemStates[item.identity] = BatchItemState.success;
            _batchItemErrors.remove(item.identity);
          });
        }
      } catch (e) {
        final errorMessage = formatBatchError(e);
        if (mounted) {
          setState(() {
            _batchItemStates[item.identity] = BatchItemState.failed;
            _batchItemErrors[item.identity] = errorMessage;
          });
        }
      }

      if (mounted) {
        setState(() {
          _batchProgress = _buildBatchProgressState(
            actionType: BatchOperationType.download,
            isRunning: true,
            runTotalCount: items.length,
            runCompletedCount: index + 1,
            currentItemName: index == items.length - 1
                ? null
                : item.torrent.name,
            retryableContext: effectiveContext,
          );
        });
      }

      if (index < items.length - 1) {
        final nextSiteConfig =
            effectiveContext.sitesById?[items[index + 1].siteId];
        final intervalMs = math.max(
          0,
          nextSiteConfig?.operationIntervalMs ?? 500,
        );
        if (intervalMs > 0) {
          await Future.delayed(Duration(milliseconds: intervalMs));
        }
      }
    }

    if (mounted) {
      setState(() {
        _batchProgress = _buildBatchProgressState(
          actionType: BatchOperationType.download,
          isRunning: false,
          runTotalCount: items.length,
          runCompletedCount: items.length,
          retryableContext: effectiveContext,
        );
      });

      final batchProgress = _batchProgress!;
      final actionLabel = batchProgress.actionLabel;
      final message = batchProgress.failureCount == 0
          ? '$actionLabel完成，成功${batchProgress.successCount}个项目'
          : '$actionLabel完成，成功${batchProgress.successCount}个，失败${batchProgress.failureCount}个';

      if (batchProgress.failureCount == 0) {
        _closeBatchProgress();
        NotificationHelper.showSuccess(
          context,
          message,
          duration: const Duration(seconds: 2),
        );
      } else {
        NotificationHelper.showError(
          context,
          message,
          duration: const Duration(seconds: 2),
        );
      }
    }
  }

  Future<void> _retryFailedBatchItems() async {
    final batchProgress = _batchProgress;
    if (batchProgress == null ||
        batchProgress.isRunning ||
        batchProgress.failedItems.isEmpty) {
      return;
    }

    final retryContext = batchProgress.retryableContext;
    if (retryContext is! BatchDownloadContext) return;

    await _runBatchDownloadOperation(
      items: batchProgress.failedItems.map((failure) => failure.item).toList(),
      downloadContext: retryContext,
      preserveExistingState: true,
    );
  }

  Future<void> _retrySingleBatchItem(AggregateSearchResultItem item) async {
    final batchProgress = _batchProgress;
    if (batchProgress == null ||
        batchProgress.isRunning ||
        _batchItemStateFor(item.identity) != BatchItemState.failed) {
      return;
    }

    final retryContext = batchProgress.retryableContext;
    if (retryContext is! BatchDownloadContext) return;

    await _runBatchDownloadOperation(
      items: [item],
      downloadContext: retryContext,
      preserveExistingState: true,
    );
  }

  VoidCallback? _buildRetryCallbackForItem(AggregateSearchResultItem item) {
    final batchProgress = _batchProgress;
    if (batchProgress == null ||
        batchProgress.isRunning ||
        _batchItemStateFor(item.identity) != BatchItemState.failed) {
      return null;
    }

    final isTrackedFailure = batchProgress.failedItems.any(
      (failure) => failure.itemId == item.identity,
    );
    if (!isTrackedFailure) {
      return null;
    }

    return () => unawaited(_retrySingleBatchItem(item));
  }

  Widget _buildBatchProgressCard() {
    final batchProgress = _batchProgress;
    if (batchProgress == null) {
      return const SizedBox.shrink();
    }
    return BatchProgressCard<AggregateSearchResultItem>(
      progress: batchProgress,
      margin: const EdgeInsets.only(top: 8),
      onRetryAll: _retryFailedBatchItems,
      onRetryItem: (item) => unawaited(_retrySingleBatchItem(item)),
      onClose: _closeBatchProgress,
    );
  }

  // 取消选中模式
  void _onCancelSelection() {
    final wasSelecting = _isSelectionMode;
    if (mounted) {
      setState(() {
        _isSelectionMode = false;
        _selectedItems.clear();
        _isDraggingSelection = false;
        _dragStartIndex = null;
        _lastSelectedIndex = null;
        _preDragSelectedItems.clear();
      });
      if (wasSelecting) widget.onSelectionModeChanged?.call(false);
    }
  }

  // 收藏/取消收藏功能
  Future<void> _onToggleCollection(AggregateSearchResultItem item) async {
    final newCollectionState = !item.torrent.collection;

    // 立即更新UI状态
    if (mounted) {
      setState(() {
        item.torrent.collection = newCollectionState;
      });
    }

    // 异步后台请求
    try {
      final sites = await context.read<StorageService>().loadSiteConfigs(
        includeApiKeys: true,
      );
      final siteConfig = sites.firstWhere((site) => site.id == item.siteId);
      await ApiService.instance.toggleCollection(
        id: item.torrent.id,
        make: newCollectionState,
        siteConfig: siteConfig,
      );

      // 显示成功提示
      if (mounted) {
        NotificationHelper.showSuccess(
          context,
          newCollectionState ? '已收藏' : '已取消收藏',
          duration: const Duration(seconds: 1),
        );
      }
    } catch (e) {
      // 请求失败，恢复原状态
      if (mounted) {
        setState(() {
          item.torrent.collection = !newCollectionState;
        });
        NotificationHelper.showError(context, '收藏操作失败：$e');
      }
    }
  }

  void _setFastScrolling(bool v) {
    if (_isFastScrolling == v) return;
    setState(() {
      _isFastScrolling = v;
    });
  }
}

class _AggregateSearchErrorBanner extends StatelessWidget {
  const _AggregateSearchErrorBanner({
    required this.errorCount,
    required this.retrying,
    required this.onTap,
  });

  final int errorCount;
  final bool retrying;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFFFFC46B) : const Color(0xFF9A5A00);
    final background = Color.alphaBlend(
      accent.withValues(alpha: isDark ? 0.12 : 0.08),
      colorScheme.surfaceContainerLow,
    );

    return Material(
      key: const ValueKey('aggregate-search-error-banner'),
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: accent.withValues(alpha: 0.28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 24, color: accent),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        retrying
                            ? '正在重试 $errorCount 个站点'
                            : '$errorCount 个站点未响应',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        retrying ? '已保留当前搜索结果' : '其他站点结果已正常显示',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                if (retrying)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accent,
                    ),
                  )
                else ...[
                  Text(
                    '查看',
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: accent, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 20, color: accent),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AggregateSearchErrorEntry {
  const _AggregateSearchErrorEntry({
    required this.siteId,
    required this.siteName,
    required this.reason,
  });

  final String siteId;
  final String siteName;
  final String reason;
}

class _AggregateSearchErrorSheet extends StatelessWidget {
  const _AggregateSearchErrorSheet({
    required this.errors,
    required this.siteConfigs,
  });

  final Map<String, String> errors;
  final Future<List<SiteConfig>> siteConfigs;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // showDragHandle 会额外占用高度，内容区使用 52% 后整体约为屏幕的 58%。
    final sheetHeight = MediaQuery.sizeOf(context).height * 0.52;

    return SizedBox(
      key: const ValueKey('aggregate-search-error-sheet'),
      height: sheetHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '未响应的站点',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '请求超时，不影响其他搜索结果',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              child: FutureBuilder<List<SiteConfig>>(
                future: siteConfigs,
                builder: (context, snapshot) {
                  final siteNames = {
                    for (final site in snapshot.data ?? const <SiteConfig>[])
                      site.id: site.name,
                  };
                  final entries = errors.entries
                      .map(
                        (entry) => _AggregateSearchErrorEntry(
                          siteId: entry.key,
                          siteName: siteNames[entry.key] ?? entry.key,
                          reason: AggregateSearchViewState._shortErrorReason(
                            entry.value,
                          ),
                        ),
                      )
                      .toList();

                  return ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return SizedBox(
                        key: ValueKey('aggregate-search-error-${entry.siteId}'),
                        height: 48,
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm,
                                ),
                              ),
                              child: Icon(
                                Icons.public_rounded,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Text(
                                entry.siteName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyLarge,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Flexible(
                              child: Text(
                                entry.reason,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const ValueKey('aggregate-search-retry-button'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text('重试 ${errors.length} 个站点'),
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('暂不处理'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AggregateSearchScrollbar extends StatefulWidget {
  final ScrollController controller;
  final List<_SiteSection> sections;
  final ValueChanged<bool> onFastScrollingChanged;

  const _AggregateSearchScrollbar({
    required this.controller,
    required this.sections,
    required this.onFastScrollingChanged,
  });

  @override
  State<_AggregateSearchScrollbar> createState() =>
      _AggregateSearchScrollbarState();
}

class _AggregateSearchScrollbarState extends State<_AggregateSearchScrollbar> {
  double _scrollFraction = 0.0;
  String? _overlaySiteName;
  double _overlayOpacity = 0.0;
  Timer? _overlayTimer;
  bool _isDragging = false; // 标志是否正在拖动

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_updateScrollFraction);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_updateScrollFraction);
    _overlayTimer?.cancel();
    super.dispose();
  }

  void _updateScrollFraction() {
    if (!widget.controller.hasClients) return;
    // 拖动时不更新，避免与手动更新冲突
    if (_isDragging) return;
    final max = widget.controller.position.maxScrollExtent;
    final px = widget.controller.position.pixels;
    final f = max > 0 ? (px / max).clamp(0.0, 1.0) : 0.0;
    if (f != _scrollFraction) {
      setState(() {
        _scrollFraction = f;
      });
    }
  }

  void _handleScrollbarDrag(
    double dy,
    double totalHeight, {
    bool initial = false,
  }) {
    final sections = widget.sections;
    final section = sections.firstWhere(
      (s) => dy >= s.start && dy <= s.start + s.extent,
      orElse: () => sections.isNotEmpty ? sections.last : _SiteSection.empty,
    );
    if (section == _SiteSection.empty) return;
    _overlayTimer?.cancel();

    // 仅当状态只有变化时才调用 setState
    if (_overlaySiteName != section.siteName || _overlayOpacity != 1.0) {
      setState(() {
        _overlaySiteName = section.siteName;
        _overlayOpacity = 1.0;
      });
    }

    if (initial) {
      if (widget.controller.hasClients) {
        final fraction = section.start / totalHeight;
        widget.controller.jumpTo(
          widget.controller.position.maxScrollExtent * fraction,
        );
      }
    }
  }

  void _startOverlayFadeOut() {
    _overlayTimer?.cancel();
    _overlayTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) {
        setState(() {
          _overlayOpacity = 0.0;
        });
      }
    });
  }

  void _scrollToFraction(double f) {
    if (!widget.controller.hasClients) return;
    // 增加安全性检查，防止 NaN 导致断言错误
    if (f.isNaN || f.isInfinite) return;

    final max = widget.controller.position.maxScrollExtent;
    final clampedF = f.clamp(0.0, 1.0);
    final target = max * clampedF;

    try {
      widget.controller.jumpTo(target);
    } catch (_) {
      // 忽略滚动过程中的潜在错误
    }

    if (_scrollFraction != clampedF) {
      setState(() {
        _scrollFraction = clampedF;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalHeight = constraints.maxHeight;
        return Stack(
          children: [
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 20,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapDown: (details) {
                  if (totalHeight <= 0) return;
                  final y = details.localPosition.dy;
                  final fraction = (y / totalHeight).clamp(0.0, 1.0);
                  _scrollToFraction(fraction);
                  final sec = widget.sections.firstWhere(
                    (s) => y >= s.start && y <= s.start + s.extent,
                    orElse: () => _SiteSection.empty,
                  );
                  if (sec != _SiteSection.empty) {
                    setState(() {
                      _overlaySiteName = sec.siteName;
                      _overlayOpacity = 1.0;
                    });
                  }
                  _startOverlayFadeOut();
                },
                onPanStart: (details) {
                  if (totalHeight <= 0) return;
                  setState(() {
                    _isDragging = true;
                  });
                  widget.onFastScrollingChanged(true);
                  _handleScrollbarDrag(
                    details.localPosition.dy,
                    totalHeight,
                    initial: true,
                  );
                },
                onPanUpdate: (details) {
                  if (totalHeight <= 0) return;
                  _handleScrollbarDrag(details.localPosition.dy, totalHeight);
                  final y = details.localPosition.dy;
                  final fraction = (y / totalHeight).clamp(0.0, 1.0);
                  // 拖动时也需要更新状态以重绘滑块位置
                  _scrollToFraction(fraction);
                },
                onPanEnd: (details) {
                  setState(() {
                    _isDragging = false;
                  });
                  widget.onFastScrollingChanged(false);
                  _startOverlayFadeOut();
                  // 拖动结束后同步最终状态
                  _updateScrollFraction();
                },
                child: Align(
                  alignment: Alignment.centerRight,
                  child: CustomPaint(
                    size: Size(8, totalHeight),
                    painter: _SiteScrollbarPainter(
                      sections: widget.sections,
                      fraction: _scrollFraction,
                      knobColor: Theme.of(context).colorScheme.primary,
                      knobBorder: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
            if (_overlaySiteName != null)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: true,
                  child: AnimatedOpacity(
                    opacity: _overlayOpacity,
                    duration: _overlayOpacity == 1.0
                        ? Duration.zero
                        : const Duration(seconds: 1),
                    child: Container(
                      color: Theme.of(context).colorScheme.scrim
                          .withValues(alpha: 0.35),
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.2),
                              blurRadius: 8,
                              spreadRadius: 0,
                            ),
                          ],
                        ),
                        child: Text(
                          _overlaySiteName!,
                          style:
                              Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer,
                                    fontWeight: FontWeight.w600,
                                  ) ??
                              TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onPrimaryContainer,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SiteSection {
  final String siteId;
  final String siteName;
  final Color color;
  final double start;
  final double extent;
  final int firstIndex;

  const _SiteSection({
    required this.siteId,
    required this.siteName,
    required this.color,
    required this.start,
    required this.extent,
    required this.firstIndex,
  });

  static const empty = _SiteSection(
    siteId: '',
    siteName: '',
    color: Colors.transparent,
    start: 0,
    extent: 0,
    firstIndex: 0,
  );
}

class _SiteScrollbarPainter extends CustomPainter {
  final List<_SiteSection> sections;
  final double fraction;
  final Color knobColor;
  final Color knobBorder;

  _SiteScrollbarPainter({
    required this.sections,
    required this.fraction,
    required this.knobColor,
    required this.knobBorder,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final s in sections) {
      paint.color = s.color.withValues(alpha: 0.8);
      canvas.drawRect(
        Rect.fromLTWH(size.width - 4, s.start, 4, s.extent),
        paint,
      );
    }

    final knobSize = 18.0;
    final y = (size.height - knobSize) * fraction;
    final knobPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = knobColor;
    canvas.drawCircle(
      Offset(size.width - 2, y + knobSize / 2),
      knobSize / 2,
      knobPaint,
    );
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..color = knobBorder
      ..strokeWidth = 2;
    canvas.drawCircle(
      Offset(size.width - 2, y + knobSize / 2),
      knobSize / 2,
      borderPaint,
    );
  }

  @override
  bool shouldRepaint(_SiteScrollbarPainter oldDelegate) {
    return oldDelegate.sections != sections ||
        oldDelegate.fraction != fraction ||
        oldDelegate.knobColor != knobColor ||
        oldDelegate.knobBorder != knobBorder;
  }
}
