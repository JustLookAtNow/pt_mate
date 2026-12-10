import '../utils/screen_utils.dart';

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/app_models.dart';
import '../services/settings/display_settings_manager.dart';
import '../services/storage/storage_service.dart';
import '../services/theme/app_tokens.dart';

import 'dart:math' as math;

import '../utils/format.dart';
import 'cached_network_image.dart';
import 'full_screen_image_viewer.dart';
import 'torrent_swipe_actions.dart';

// Helper method to parse rating
// Using a static final RegExp to avoid recompiling the pattern on every call, improving performance.
final RegExp _ratingRegExp = RegExp(r'([0-9]+(?:\.[0-9]+)?)');

const double _mobileCoverWidth = 64;
const double _mobileCoverHeight = 90;
const double _desktopCoverWidth = 56;
const double _desktopCoverHeight = 80;
const double _desktopNoCoverSideHeight = 72;
const double _homeCoverAspectRatio = 160 / 241;

bool _hasRatingValue(String? r) {
  if (r == null) return false;
  final t = r.trim();
  if (t.isEmpty || t == 'N/A') return false;
  final m = _ratingRegExp.firstMatch(t);
  if (m == null) return false;
  final v = double.tryParse(m.group(1)!);
  return v != null && v > 0;
}

Color _resolveAggregateSiteColor(BuildContext context, String siteName) {
  try {
    final storage = Provider.of<StorageService>(context, listen: false);
    final sites = storage.siteConfigsCache ?? [];
    final found = sites.firstWhere(
      (s) => s.name == siteName,
      orElse: () => const SiteConfig(id: '', name: '', baseUrl: ''),
    );
    if (found.siteColor != null) return Color(found.siteColor!);
  } catch (_) {}
  final primaries = Colors.primaries;
  return primaries[(siteName.hashCode.abs()) % primaries.length];
}

Color _onAggregateSiteColor(Color color) {
  return color.computeLuminance() > 0.5 ? Colors.black : Colors.white;
}

enum TorrentListPresentation { standard, homeCard, homeTable }

/// 种子列表项组件
///
/// 可复用的种子列表项组件，支持：
/// - 基本种子信息显示（名称、描述、大小、做种/下载数等）
/// - 优惠标签显示
/// - 收藏和下载功能按钮
/// - 选择模式支持
/// - 聚合搜索模式下的站点名称显示
class TorrentListItem extends StatelessWidget {
  /// 种子数据
  final TorrentItem torrent;

  /// 是否被选中
  final bool isSelected;

  /// 是否处于选择模式
  final bool isSelectionMode;

  /// 当前站点配置（用于判断功能支持）
  final SiteConfig? currentSite;

  /// 是否为聚合搜索模式
  final bool isAggregateMode;

  /// 聚合搜索模式下的站点名称
  final String? siteName;
  final bool? suspendImageLoading;

  /// 用户全局设置的封面显示偏好（true=自动，false=不显示）
  final bool? showCoverSetting;

  final TorrentListPresentation presentation;

  /// 点击事件回调
  final VoidCallback? onTap;

  /// 长按事件回调
  final VoidCallback? onLongPress;

  /// 收藏切换回调
  final VoidCallback? onToggleCollection;

  /// 下载回调
  final VoidCallback? onDownload;

  /// 点击封面回调；为 null 时保留内置的全屏预览行为
  final VoidCallback? onCoverTap;

  final BatchOperationType? batchOperationType;
  final BatchItemState batchItemState;
  final String? batchErrorMessage;
  final VoidCallback? onRetryBatchAction;

  const TorrentListItem({
    super.key,
    required this.torrent,
    required this.isSelected,
    required this.isSelectionMode,
    this.currentSite,
    this.isAggregateMode = false,
    this.siteName,
    this.onTap,
    this.onLongPress,
    this.onToggleCollection,
    this.onDownload,
    this.onCoverTap,
    this.suspendImageLoading,
    this.showCoverSetting,
    this.presentation = TorrentListPresentation.standard,
    this.batchOperationType,
    this.batchItemState = BatchItemState.idle,
    this.batchErrorMessage,
    this.onRetryBatchAction,
  });

  @override
  Widget build(BuildContext context) {
    final isMobile = !ScreenUtils.isLargeScreen(context);
    final homeFeed = presentation != TorrentListPresentation.standard;
    final homeTable = presentation == TorrentListPresentation.homeTable;
    // 将站点配置的 showCover 与用户全局设置做与运算
    final siteShowCover = currentSite?.features.showCover ?? true;
    final showCover = siteShowCover && (showCoverSetting ?? true);

    final hasDouban = _hasRatingValue(torrent.doubanRating);
    final hasImdb = _hasRatingValue(torrent.imdbRating);
    final hasAnyRating = hasDouban || hasImdb;
    final effectiveShowCover = showCover && (suspendImageLoading != true);
    final isCompactDesktopNoCover = !isMobile && !effectiveShowCover;
    final double desktopSideHeight = effectiveShowCover
        ? _desktopCoverHeight
        : _desktopNoCoverSideHeight;
    final aggregateSiteColor = isAggregateMode && siteName != null
        ? _resolveAggregateSiteColor(context, siteName!)
        : null;
    final colorScheme = Theme.of(context).colorScheme;
    final cardBorderColor = aggregateSiteColor != null
        ? aggregateSiteColor.withValues(alpha: isSelected ? 0.85 : 0.65)
        : isSelected
        ? colorScheme.primary.withValues(alpha: 0.6)
        : colorScheme.outline.withValues(alpha: 0.15);
    final cardBorderWidth = aggregateSiteColor != null && isSelected
        ? 1.5
        : 1.0;
    final cardColor = homeFeed
        ? Color.alphaBlend(
            colorScheme.primary.withValues(alpha: isSelected ? 0.16 : 0.055),
            colorScheme.surfaceContainerLowest,
          )
        : isSelected
        ? colorScheme.primary.withValues(alpha: 0.1)
        : colorScheme.surfaceContainerLow;

    // 构建主要内容
    final mainContent = Container(
      margin: homeTable
          ? EdgeInsets.zero
          : EdgeInsets.symmetric(
              horizontal: isMobile && homeFeed ? 10 : (isMobile ? 4 : 8),
              vertical: homeFeed
                  ? (isMobile ? 2 : 4)
                  : (isCompactDesktopNoCover ? 2 : 3),
            ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 主体卡片内容
          Container(
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: homeTable ? null : BorderRadius.circular(12),
              border: homeTable
                  ? Border(
                      bottom: BorderSide(color: colorScheme.outlineVariant),
                    )
                  : Border.all(color: cardBorderColor, width: cardBorderWidth),
            ),
            child: ClipRRect(
              borderRadius: homeTable
                  ? BorderRadius.zero
                  : BorderRadius.circular(12),
              child: CustomPaint(
                painter: homeFeed
                    ? _TorrentItemTexture(
                        colorScheme.primary.withValues(
                          alpha: colorScheme.brightness == Brightness.dark
                              ? 0.08
                              : 0.045,
                        ),
                      )
                    : null,
                child: Stack(
                  children: [
                    // 移动端已收藏大红心背景
                    if (isMobile && !homeFeed && torrent.collection)
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: Icon(
                          Icons.favorite,
                          color: Colors.red.withValues(alpha: 0.7),
                          size: 30,
                        ),
                      ),
                    Padding(
                      padding: homeTable
                          ? EdgeInsets.zero
                          : homeFeed
                          ? const EdgeInsets.all(8)
                          : EdgeInsets.symmetric(
                              horizontal: isMobile ? 3 : 4,
                              vertical: isCompactDesktopNoCover ? 2 : 4,
                            ),
                      child: _TorrentListItemRow(
                        torrent: torrent,
                        presentation: presentation,
                        currentSite: currentSite,
                        isAggregateMode: isAggregateMode,
                        siteName: siteName,
                        isMobile: isMobile,
                        effectiveShowCover: effectiveShowCover,
                        hasDouban: hasDouban,
                        hasImdb: hasImdb,
                        hasAnyRating: hasAnyRating,
                        desktopSideHeight: desktopSideHeight,
                        batchOperationType: batchOperationType,
                        batchItemState: batchItemState,
                        batchErrorMessage: batchErrorMessage,
                        onRetryBatchAction: onRetryBatchAction,
                        onToggleCollection: onToggleCollection,
                        onDownload: onDownload,
                        onCoverTap: onCoverTap,
                        aggregateSiteColor: aggregateSiteColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    // 移动布局可选择按钮菜单或直接执行双向滑动操作。
    if (isMobile) {
      final swipeMode = context
          .select<DisplaySettingsManager, TorrentSwipeMode>(
            (settings) => settings.torrentSwipeMode,
          );
      if (swipeMode == TorrentSwipeMode.swipeActions) {
        return TorrentSwipeActions(
          key: ValueKey('${currentSite?.id}:$siteName:${torrent.id}'),
          enabled: !isSelectionMode,
          collected: torrent.collection,
          onCollection: (currentSite?.features.supportCollection ?? true)
              ? onToggleCollection
              : null,
          onDownload: (currentSite?.features.supportDownload ?? true)
              ? onDownload
              : null,
          onTap: onTap,
          onLongPress: onLongPress,
          child: mainContent,
        );
      }
      return _SwipeableItem(
        onTap: onTap,
        onLongPress: onLongPress,
        actionBuilder: (context, close) => _buildSwipeActions(context, close),
        isAggregateMode: isAggregateMode,
        child: mainContent,
      );
    } else {
      // 桌面端直接返回带手势检测的内容（附加右键长按等效功能）
      return GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress,
        child: mainContent,
      );
    }
  }

  // 构建左滑动作按钮
  List<Widget> _buildSwipeActions(BuildContext context, VoidCallback close) {
    List<Widget> actions = [];
    final favoriteDisabled = onToggleCollection == null;
    final downloadDisabled = onDownload == null;

    // 添加收藏按钮（如果支持）
    if (currentSite?.features.supportCollection ?? true) {
      actions.add(
        Container(
          width: 60,
          margin: const EdgeInsets.only(left: 4),
          child: Material(
            color: favoriteDisabled
                ? Theme.of(context).disabledColor.withValues(alpha: 0.6)
                : torrent.collection
                ? (Theme.of(context).brightness == Brightness.dark
                      ? Colors.red.shade800
                      : Colors.red)
                : (Theme.of(context).brightness == Brightness.dark
                      ? Theme.of(context).colorScheme.secondary
                            .withValues(alpha: 0.7)
                      : Theme.of(context).colorScheme.secondary),
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: favoriteDisabled
                  ? null
                  : () {
                      close();
                      if (onToggleCollection != null) onToggleCollection!();
                    },
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    torrent.collection ? Icons.favorite : Icons.favorite_border,
                    color: Colors.white,
                    size: 20,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    torrent.collection ? '取消' : '收藏',
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // 添加下载按钮（如果支持）
    if (currentSite?.features.supportDownload ?? true) {
      actions.add(
        Container(
          width: 60,
          margin: const EdgeInsets.only(left: 4),
          child: Material(
            color: downloadDisabled
                ? Theme.of(context).disabledColor.withValues(alpha: 0.6)
                : Theme.of(context).brightness == Brightness.dark
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.7)
                : Theme.of(context).colorScheme.primary,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: downloadDisabled
                  ? null
                  : () {
                      close();
                      if (onDownload != null) onDownload!();
                    },
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.download_outlined, color: Colors.white, size: 20),
                  const SizedBox(height: 2),
                  Text(
                    '下载',
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (onRetryBatchAction != null) {
      actions.add(
        Container(
          width: 60,
          margin: const EdgeInsets.only(left: 4),
          child: Material(
            color: Theme.of(context).colorScheme.error,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                close();
                onRetryBatchAction!();
              },
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.refresh, color: Colors.white, size: 20),
                  SizedBox(height: 2),
                  Text(
                    '重试',
                    style: TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return actions;
  }
}

class _TorrentItemTexture extends CustomPainter {
  const _TorrentItemTexture(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final (top, bottom) in const [(0.64, 0.42), (0.92, 0.70)]) {
      final facet = Path()
        ..moveTo(size.width * top, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(size.width * bottom, size.height)
        ..close();
      canvas.drawPath(facet, paint);
    }
  }

  @override
  bool shouldRepaint(_TorrentItemTexture oldDelegate) =>
      oldDelegate.color != color;
}

/// Column geometry shared by the wide home feed and its header.
class HomeTorrentTableHeader extends StatelessWidget {
  const HomeTorrentTableHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ColoredBox(
      color: colors.primaryContainer,
      child: DefaultTextStyle(
        style: theme.textTheme.labelMedium!.copyWith(
          color: colors.onPrimaryContainer,
        ),
        child: const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: _HomeTorrentTableColumns.inset,
            vertical: 10,
          ),
          child: _HomeTorrentTableColumns(
            resource: Text('资源'),
            size: Text('大小'),
            peers: Text('上传 / 下载'),
            published: Text('发布时间'),
            activity: SizedBox.shrink(),
            actions: SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

class _HomeTorrentTableColumns extends StatelessWidget {
  static const double inset = 14;

  const _HomeTorrentTableColumns({
    required this.resource,
    required this.size,
    required this.peers,
    required this.published,
    required this.activity,
    required this.actions,
  });

  final Widget resource;
  final Widget size;
  final Widget peers;
  final Widget published;
  final Widget activity;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: resource,
          ),
        ),
        SizedBox(width: 88, child: size),
        SizedBox(width: 116, child: peers),
        SizedBox(width: 112, child: published),
        SizedBox(width: 68, child: activity),
        SizedBox(width: 82, child: actions),
      ],
    );
  }
}

class _TorrentListItemRow extends StatelessWidget {
  final TorrentItem torrent;
  final TorrentListPresentation presentation;
  final SiteConfig? currentSite;
  final bool isAggregateMode;
  final String? siteName;
  final bool isMobile;
  final bool effectiveShowCover;
  final bool hasDouban;
  final bool hasImdb;
  final bool hasAnyRating;
  final double desktopSideHeight;
  final BatchOperationType? batchOperationType;
  final BatchItemState batchItemState;
  final String? batchErrorMessage;
  final VoidCallback? onRetryBatchAction;
  final VoidCallback? onToggleCollection;
  final VoidCallback? onDownload;
  final VoidCallback? onCoverTap;
  final Color? aggregateSiteColor;

  const _TorrentListItemRow({
    required this.torrent,
    required this.presentation,
    this.currentSite,
    required this.isAggregateMode,
    this.siteName,
    required this.isMobile,
    required this.effectiveShowCover,
    required this.hasDouban,
    required this.hasImdb,
    required this.hasAnyRating,
    required this.desktopSideHeight,
    this.batchOperationType,
    required this.batchItemState,
    this.batchErrorMessage,
    this.onRetryBatchAction,
    this.onToggleCollection,
    this.onDownload,
    this.onCoverTap,
    this.aggregateSiteColor,
  });

  @override
  Widget build(BuildContext context) {
    final homeTable = presentation == TorrentListPresentation.homeTable;
    final cover = effectiveShowCover
        ? TorrentCover(
            torrent: torrent,
            currentSite: currentSite,
            isMobile: isMobile,
            hasDouban: hasDouban,
            hasImdb: hasImdb,
            onTap: onCoverTap,
            presentation: presentation,
          )
        : null;
    final info = TorrentInfo(
      torrent: torrent,
      currentSite: currentSite,
      isAggregateMode: isAggregateMode,
      siteName: siteName,
      isMobile: isMobile,
      showCover: effectiveShowCover,
      hasDouban: hasDouban,
      hasImdb: hasImdb,
      hasAnyRating: hasAnyRating,
      batchOperationType: batchOperationType,
      batchItemState: batchItemState,
      batchErrorMessage: batchErrorMessage,
      onRetryBatchAction: onRetryBatchAction,
      aggregateSiteColor: aggregateSiteColor,
      presentation: presentation,
    );
    if (!isMobile && presentation != TorrentListPresentation.standard) {
      final actions = TorrentActions(
        torrent: torrent,
        currentSite: currentSite,
        onToggleCollection: onToggleCollection,
        onDownload: onDownload,
        compact: true,
        horizontal: true,
      );
      return Padding(
        padding: homeTable
            ? const EdgeInsets.symmetric(
                horizontal: _HomeTorrentTableColumns.inset,
                vertical: AppSpacing.sm,
              )
            : EdgeInsets.zero,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ?cover,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: AppSpacing.sm),
                    child: _TagsRatingRow(
                      torrent: torrent,
                      homeFeed: true,
                      alignRatingsRight: true,
                      bottomSpacing: 4,
                      ratingBadges: hasAnyRating
                          ? _RatingBadges(
                              torrent: torrent,
                              hasDouban: hasDouban,
                              hasImdb: hasImdb,
                              numericOnly: false,
                              alignment: WrapAlignment.end,
                            )
                          : null,
                    ),
                  ),
                  if (homeTable)
                    _buildHomeTableContent(context, info, actions)
                  else
                    Row(
                      children: [
                        Expanded(child: info),
                        const SizedBox(width: AppSpacing.sm),
                        actions,
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final row = Row(
      crossAxisAlignment: isMobile
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.stretch,
      children: [
        ?cover,
        Expanded(child: info),
        // 桌面端显示操作按钮
        if (!isMobile) ...[
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Container(
              width: 1,
              height: math.max(60, desktopSideHeight - 16),
              color: Theme.of(context).colorScheme.outlineVariant
                  .withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(width: 4),
          SizedBox(
            height: math.max(60, desktopSideHeight - 8),
            child: TorrentActions(
              torrent: torrent,
              currentSite: currentSite,
              onToggleCollection: onToggleCollection,
              onDownload: onDownload,
              compact: !effectiveShowCover,
            ),
          ),
        ],
      ],
    );

    return isMobile ? row : IntrinsicHeight(child: row);
  }

  Widget _buildHomeTableContent(
    BuildContext context,
    Widget info,
    Widget actions,
  ) {
    final stats = _TorrentStats(torrent, currentSite);
    return DefaultTextStyle.merge(
      style: TextStyle(
        fontSize: AppFontSize.meta,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      child: _HomeTorrentTableColumns(
        resource: info,
        size: Align(alignment: Alignment.centerLeft, child: stats.size),
        peers: Wrap(
          spacing: 7,
          runSpacing: 2,
          children: [stats.seeders(context), stats.leechers(context)],
        ),
        published: stats.published(context),
        activity: Wrap(
          spacing: 5,
          runSpacing: 2,
          children: [?stats.comments(context), ?stats.history(context)],
        ),
        actions: actions,
      ),
    );
  }
}

class TorrentInfo extends StatelessWidget {
  final TorrentItem torrent;
  final TorrentListPresentation presentation;
  final SiteConfig? currentSite;
  final bool isAggregateMode;
  final String? siteName;
  final bool isMobile;
  final bool showCover;
  final bool hasDouban;
  final bool hasImdb;
  final bool hasAnyRating;
  final BatchOperationType? batchOperationType;
  final BatchItemState batchItemState;
  final String? batchErrorMessage;
  final VoidCallback? onRetryBatchAction;
  final Color? aggregateSiteColor;

  const TorrentInfo({
    super.key,
    required this.torrent,
    this.presentation = TorrentListPresentation.standard,
    this.currentSite,
    required this.isAggregateMode,
    this.siteName,
    required this.isMobile,
    required this.showCover,
    required this.hasDouban,
    required this.hasImdb,
    required this.hasAnyRating,
    this.batchOperationType,
    this.batchItemState = BatchItemState.idle,
    this.batchErrorMessage,
    this.onRetryBatchAction,
    this.aggregateSiteColor,
  });

  String _batchActionLabel() {
    switch (batchOperationType) {
      case BatchOperationType.favorite:
        return '收藏';
      case BatchOperationType.download:
        return '下载';
      case null:
        return '操作';
    }
  }

  Widget? _buildBatchStatus(BuildContext context) {
    switch (batchItemState) {
      case BatchItemState.idle:
        return null;
      case BatchItemState.running:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '批量${_batchActionLabel()}中',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        );
      case BatchItemState.success:
        final successContainerColor = Theme.of(context)
            .colorScheme
            .tertiaryContainer;
        final successForegroundColor = Theme.of(context)
            .colorScheme
            .onTertiaryContainer;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: successContainerColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_circle, size: 14, color: successForegroundColor),
              const SizedBox(width: 6),
              Text(
                '批量${_batchActionLabel()}成功',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: successForegroundColor),
              ),
            ],
          ),
        );
      case BatchItemState.failed:
        return Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Tooltip(
              message: batchErrorMessage ?? '批量${_batchActionLabel()}失败',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer
                      .withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 14,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '批量${_batchActionLabel()}失败',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (onRetryBatchAction != null)
              FilledButton.tonalIcon(
                onPressed: onRetryBatchAction,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                ),
                icon: const Icon(Icons.refresh, size: 14),
                label: const Text('重试'),
              ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final batchStatus = _buildBatchStatus(context);
    final homeFeed = presentation != TorrentListPresentation.standard;
    final homeTable = presentation == TorrentListPresentation.homeTable;
    final isCompactDesktopNoCover = !isMobile && !showCover;
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.sm,
        right: isMobile ? AppSpacing.xs : 0,
        top: isCompactDesktopNoCover ? 0 : 2,
        bottom: isCompactDesktopNoCover ? 0 : 2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!homeFeed || isMobile)
            _TagsRatingRow(
              torrent: torrent,
              homeFeed: homeFeed,
              bottomSpacing: homeFeed ? 4 : (isCompactDesktopNoCover ? 1 : 2),
              ratingBadges: !showCover && hasAnyRating
                  ? _RatingBadges(
                      torrent: torrent,
                      hasDouban: hasDouban,
                      hasImdb: hasImdb,
                      compact: isMobile,
                      numericOnly: homeFeed && isMobile,
                    )
                  : null,
            ),
          Tooltip(
            message: torrent.name,
            excludeFromSemantics: true,
            child: Text(
              torrent.name,
              maxLines: isMobile ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).textTheme.titleMedium?.color,
                fontWeight: FontWeight.bold,
                fontSize: AppFontSize.title,
                height: isCompactDesktopNoCover ? 1.15 : 1.2,
              ),
            ),
          ),
          if (!homeFeed || torrent.smallDescr.isNotEmpty) ...[
            SizedBox(height: isCompactDesktopNoCover ? 1 : 2),
            Text(
              torrent.smallDescr,
              maxLines: isMobile ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppFontSize.caption,
                color: colors.onSurfaceVariant,
                height: isCompactDesktopNoCover ? 1.15 : 1.2,
              ),
            ),
          ],
          if (!homeTable) ...[
            SizedBox(height: isCompactDesktopNoCover ? 2 : 4),
            _StatsRow(
              torrent: torrent,
              currentSite: currentSite,
              compact: isCompactDesktopNoCover,
              wrap: homeFeed,
              trailing:
                  isAggregateMode &&
                      siteName != null &&
                      aggregateSiteColor != null
                  ? _AggregateSiteChip(
                      siteName: siteName!,
                      color: aggregateSiteColor!,
                    )
                  : homeFeed && isMobile && torrent.collection
                  ? Tooltip(
                      message: '已收藏',
                      child: Icon(
                        Icons.favorite,
                        color: context.semanticColors.favorite,
                        size: 13,
                      ),
                    )
                  : null,
            ),
          ],
          if (batchStatus != null) ...[const SizedBox(height: 4), batchStatus],
        ],
      ),
    );
  }
}

class _TorrentStats {
  const _TorrentStats(this.torrent, this.currentSite);

  final TorrentItem torrent;
  final SiteConfig? currentSite;

  Widget get size => _SizeText(sizeBytes: torrent.sizeBytes);

  Widget seeders(BuildContext context) => _count(
    Icons.arrow_upward,
    torrent.seeders,
    context.semanticColors.seeders,
  );

  Widget leechers(BuildContext context) => _count(
    Icons.arrow_downward,
    torrent.leechers,
    context.semanticColors.leechers,
  );

  Widget _count(IconData icon, int value, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 12),
        const SizedBox(width: 2),
        Text('$value'),
      ],
    );
  }

  Widget published(BuildContext context) {
    return Text(
      Formatters.formatTorrentCreatedDate(torrent.createdDate),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget? comments(BuildContext context) {
    if (currentSite?.siteType != SiteType.mteam &&
        currentSite?.siteType != SiteType.nexusphp) {
      return null;
    }
    return _count(
      Icons.chat_bubble_outline,
      torrent.comments,
      Theme.of(context).colorScheme.onSurfaceVariant,
    );
  }

  Widget? history(BuildContext context) {
    if (currentSite?.features.supportHistory == false) return null;
    return switch (torrent.downloadStatus) {
      DownloadStatus.completed => Tooltip(
        message: '已完成',
        child: Icon(
          Icons.download_done,
          color: context.semanticColors.seeders,
          size: 15,
        ),
      ),
      DownloadStatus.downloading => const Tooltip(
        message: '下载中',
        child: SizedBox(
          width: 13,
          height: 13,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      DownloadStatus.none => null,
    };
  }
}

/// 底部内联统计行：做种/下载/大小/发布时间 + 评论数与下载历史状态
class _StatsRow extends StatelessWidget {
  final TorrentItem torrent;
  final SiteConfig? currentSite;
  final bool compact;
  final bool wrap;
  final Widget? trailing;

  const _StatsRow({
    required this.torrent,
    this.currentSite,
    this.compact = false,
    this.wrap = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final stats = _TorrentStats(torrent, currentSite);
    final metaStyle = TextStyle(
      fontSize: AppFontSize.meta,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      height: compact ? 1.15 : 1.2,
    );
    final date = stats.published(context);
    final comments = stats.comments(context);
    final history = stats.history(context);

    return DefaultTextStyle.merge(
      style: metaStyle,
      child: wrap
          ? Wrap(
              spacing: AppSpacing.sm,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                stats.seeders(context),
                stats.leechers(context),
                stats.size,
                date,
                ?comments,
                ?history,
                ?trailing,
              ],
            )
          : Row(
              children: [
                stats.seeders(context),
                const SizedBox(width: AppSpacing.sm),
                stats.leechers(context),
                const SizedBox(width: AppSpacing.sm),
                stats.size,
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: date),
                if (comments != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  comments,
                ],
                if (history != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  history,
                ],
                if (trailing != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  trailing!,
                ],
              ],
            ),
    );
  }
}

class _SizeText extends StatelessWidget {
  final int sizeBytes;

  const _SizeText({required this.sizeBytes});

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        Formatters.dataFromBytes(sizeBytes),
        maxLines: 1,
        softWrap: false,
      ),
    );
  }
}

/// 优惠标签徽章，用于标签行内的浅色填充样式。
class _DiscountBadge extends StatelessWidget {
  final TorrentItem torrent;

  const _DiscountBadge({required this.torrent});

  Color _color(AppSemanticColors colors) {
    switch (torrent.discount.colorType) {
      case DiscountColorType.green:
        return colors.discountFree;
      case DiscountColorType.yellow:
        return colors.discountPercent;
      case DiscountColorType.blue:
        return colors.discountOther;
      case DiscountColorType.none:
        return Colors.grey;
    }
  }

  String _text() {
    final baseText = torrent.discount.displayText;
    final endTime = torrent.discountEndTime;
    if (torrent.discount != DiscountType.normal && endTime != null) {
      final remaining = endTime.difference(DateTime.now());
      if (remaining.inMicroseconds > 0) {
        if (remaining.inHours >= 1) {
          return '$baseText ${remaining.inHours}h';
        }
        return '$baseText ${remaining.inMinutes}m';
      }
    }
    return baseText;
  }

  @override
  Widget build(BuildContext context) {
    final color = _color(context.semanticColors);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        _text(),
        style: TextStyle(
          color: color,
          fontSize: AppFontSize.badge,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
      ),
    );
  }
}

class _RatingLabel extends StatelessWidget {
  const _RatingLabel({
    required this.value,
    required this.imdb,
    required this.numericOnly,
    required this.style,
  });

  final String? value;
  final bool imdb;
  final bool numericOnly;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (!numericOnly) {
      return Text('${imdb ? 'IMDB' : '豆'} $value', style: style);
    }
    final score = _ratingRegExp.firstMatch(value ?? '')?.group(1) ?? '';
    return Text(
      score,
      semanticsLabel: '${imdb ? 'IMDb' : '豆瓣'} $score',
      style: style,
    );
  }
}

class _RatingBadges extends StatelessWidget {
  final TorrentItem torrent;
  final bool hasDouban;
  final bool hasImdb;
  final bool compact;
  final bool numericOnly;
  final WrapAlignment alignment;

  const _RatingBadges({
    required this.torrent,
    required this.hasDouban,
    required this.hasImdb,
    this.compact = false,
    required this.numericOnly,
    this.alignment = WrapAlignment.start,
  });

  Widget _buildBadge({
    required String? value,
    required bool imdb,
    required Color backgroundColor,
    required Color foregroundColor,
    BorderRadius? borderRadius,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 6,
        vertical: compact ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: borderRadius ?? BorderRadius.circular(4),
      ),
      child: _RatingLabel(
        value: value,
        imdb: imdb,
        numericOnly: numericOnly,
        style: TextStyle(
          fontSize: compact ? 9 : 10,
          color: foregroundColor,
          fontWeight: FontWeight.bold,
          height: 1.1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.semanticColors;
    return Wrap(
      alignment: alignment,
      spacing: 4,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (hasImdb)
          _buildBadge(
            value: torrent.imdbRating,
            imdb: true,
            backgroundColor: colors.imdbBadge,
            foregroundColor: colors.onImdbBadge,
          ),
        if (hasDouban)
          _buildBadge(
            value: torrent.doubanRating,
            imdb: false,
            backgroundColor: colors.doubanBadge,
            foregroundColor: colors.onDoubanBadge,
          ),
      ],
    );
  }
}

class TorrentCover extends StatefulWidget {
  final TorrentItem torrent;
  final SiteConfig? currentSite;
  final bool isMobile;
  final bool hasDouban;
  final bool hasImdb;

  /// 点击封面回调；为 null 时使用内置全屏预览
  final VoidCallback? onTap;
  final TorrentListPresentation presentation;

  const TorrentCover({
    super.key,
    required this.torrent,
    this.currentSite,
    required this.isMobile,
    required this.hasDouban,
    required this.hasImdb,
    this.onTap,
    this.presentation = TorrentListPresentation.standard,
  });

  @override
  State<TorrentCover> createState() => _TorrentCoverState();
}

class _TorrentCoverState extends State<TorrentCover> {
  Uint8List? _imageData;
  int _reloadKey = 0;

  Size get _coverSize {
    if (widget.presentation != TorrentListPresentation.standard) {
      final width = widget.isMobile ? 58.0 : 48.0;
      return Size(width, width / _homeCoverAspectRatio);
    }
    return widget.isMobile
        ? const Size(_mobileCoverWidth, _mobileCoverHeight)
        : const Size(_desktopCoverWidth, _desktopCoverHeight);
  }

  @override
  void didUpdateWidget(TorrentCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.torrent.cover != widget.torrent.cover) {
      _imageData = null;
    }
  }

  Future<void> _showCoverPreview(
    BuildContext context,
    Uint8List imageData,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (context) => FullScreenImageViewer.memory(imageData: imageData),
    );
  }

  void _reload() {
    setState(() {
      _reloadKey++;
      _imageData = null;
    });
  }

  void _handleTap(BuildContext context) {
    if (widget.torrent.cover.isEmpty) return;
    if (widget.onTap != null) {
      FocusManager.instance.primaryFocus?.unfocus();
      widget.onTap!();
      // 打开外部封面画廊后重载小图：画廊成功加载会写入 ImageHttpClient 缓存，
      // 此时重试可命中缓存（或与画廊共享同一进行中的请求）。
      _reload();
      return;
    }
    final data = _imageData;
    if (data != null) {
      _showCoverPreview(context, data);
    } else {
      _reload();
    }
  }

  Widget _buildCoverPlaceholder(
    BuildContext context, {
    required Widget icon,
    required String text,
  }) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final coverSize = _coverSize;

    return SizedBox(
      width: coverSize.width,
      height: coverSize.height,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconTheme(
              data: IconThemeData(color: color),
              child: icon,
            ),
            const SizedBox(height: 4),
            Text(text, style: TextStyle(fontSize: 10, color: color)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final torrent = widget.torrent;
    final coverSize = _coverSize;
    final colorScheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: torrent.cover.isNotEmpty ? () => _handleTap(context) : null,
      child: SizedBox(
        width: coverSize.width,
        height: coverSize.height,
        child: Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                color: AppPlaceholderColors.bone(colorScheme),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: colorScheme.outline.withValues(alpha: 0.3),
                  width: 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: torrent.cover.isNotEmpty
                    ? CachedNetworkImage(
                        key: ValueKey('${torrent.cover}::$_reloadKey'),
                        imageUrl: torrent.cover,
                        siteConfig: widget.currentSite,
                        width: coverSize.width,
                        height: coverSize.height,
                        fit: BoxFit.cover,
                        imageBuilder: (context, imageData, image) {
                          _imageData = imageData;
                          return image;
                        },
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) return child;
                          return _buildCoverPlaceholder(
                            context,
                            icon: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            text: '加载中',
                          );
                        },
                        errorBuilder: (context, error, stackTrace) {
                          return _buildCoverPlaceholder(
                            context,
                            icon: const Icon(Icons.image_outlined, size: 24),
                            text: '加载失败',
                          );
                        },
                      )
                    : _buildCoverPlaceholder(
                        context,
                        icon: const Icon(Icons.image_outlined, size: 24),
                        text: '暂无',
                      ),
              ),
            ),
            if ((widget.isMobile ||
                    widget.presentation == TorrentListPresentation.standard) &&
                (widget.hasDouban || widget.hasImdb))
              Positioned(
                left: 0,
                bottom: 0,
                child: _CoverRatingBadges(
                  torrent: torrent,
                  hasDouban: widget.hasDouban,
                  hasImdb: widget.hasImdb,
                  numericOnly:
                      widget.isMobile &&
                      widget.presentation == TorrentListPresentation.homeCard,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CoverRatingBadges extends StatelessWidget {
  final TorrentItem torrent;
  final bool hasDouban;
  final bool hasImdb;
  final bool numericOnly;

  const _CoverRatingBadges({
    required this.torrent,
    required this.hasDouban,
    required this.hasImdb,
    required this.numericOnly,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.semanticColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasImdb)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: colors.imdbBadge,
              borderRadius: BorderRadius.only(
                topRight: const Radius.circular(6),
                bottomLeft: hasDouban ? Radius.zero : const Radius.circular(6),
              ),
            ),
            child: _RatingLabel(
              value: torrent.imdbRating,
              imdb: true,
              numericOnly: numericOnly,
              style: TextStyle(
                fontSize: 10,
                color: colors.onImdbBadge,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        if (hasDouban)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: colors.doubanBadge,
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(6),
                bottomLeft: Radius.circular(6),
              ),
            ),
            child: _RatingLabel(
              value: torrent.doubanRating,
              imdb: false,
              numericOnly: numericOnly,
              style: TextStyle(
                fontSize: 10,
                color: colors.onDoubanBadge,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
      ],
    );
  }
}

class _TagsRatingRow extends StatelessWidget {
  const _TagsRatingRow({
    required this.torrent,
    required this.homeFeed,
    required this.bottomSpacing,
    this.alignRatingsRight = false,
    this.ratingBadges,
  });

  final TorrentItem torrent;
  final bool homeFeed;
  final double bottomSpacing;
  final bool alignRatingsRight;
  final Widget? ratingBadges;

  @override
  Widget build(BuildContext context) {
    final visibleTagNames = context.select<DisplaySettingsManager, Set<String>>(
      (settings) => settings.visibleTags,
    );
    final tags = <Widget>[
      if (torrent.isTop) const _TopTagIcon(),
      if (torrent.discount != DiscountType.normal)
        _DiscountBadge(torrent: torrent),
      for (final tag in torrent.tags)
        if (visibleTagNames.contains(tag.name))
          _TagChip(tag: tag, homeFeed: homeFeed),
      for (final label in torrent.catalogLabels)
        _CatalogLabelChip(label: label),
    ];
    final ratings = ratingBadges;
    if (tags.isEmpty && ratings == null) return const SizedBox.shrink();

    final wrapBadges = homeFeed && !alignRatingsRight;
    if (wrapBadges && ratings != null) tags.add(ratings);
    final tagsWrap = Wrap(
      spacing: 4,
      runSpacing: homeFeed ? 3 : 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: tags,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: bottomSpacing),
      child: wrapBadges || ratings == null
          ? tagsWrap
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: tagsWrap),
                if (tags.isNotEmpty) const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: ratings,
                ),
              ],
            ),
    );
  }
}

class TorrentActions extends StatelessWidget {
  final TorrentItem torrent;
  final SiteConfig? currentSite;
  final VoidCallback? onToggleCollection;
  final VoidCallback? onDownload;
  final bool compact;
  final bool horizontal;

  const TorrentActions({
    super.key,
    required this.torrent,
    this.currentSite,
    this.onToggleCollection,
    this.onDownload,
    this.compact = false,
    this.horizontal = false,
  });

  ButtonStyle get _compactIconButtonStyle {
    final size = compact ? 32.0 : 36.0;
    return IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      fixedSize: Size.square(size),
      minimumSize: Size.square(size),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    final buttons = <Widget>[
      // 收藏按钮 - 仅在站点支持收藏功能时显示
      if (currentSite?.features.supportCollection ?? true)
        IconButton(
          onPressed: onToggleCollection,
          icon: Icon(
            torrent.collection ? Icons.favorite : Icons.favorite_border,
            color: torrent.collection ? Colors.red : null,
          ),
          tooltip: torrent.collection ? '取消收藏' : '收藏',
          iconSize: compact ? 18 : 20,
          style: _compactIconButtonStyle,
        ),
      // 下载按钮 - 仅在站点支持下载功能时显示
      if (currentSite?.features.supportDownload ?? true)
        IconButton(
          onPressed: onDownload,
          icon: const Icon(Icons.download_outlined),
          tooltip: '下载',
          iconSize: compact ? 18 : 20,
          style: _compactIconButtonStyle,
        ),
    ];
    if (horizontal) {
      return Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons);
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: buttons,
    );
  }
}

class _AggregateSiteChip extends StatelessWidget {
  final String siteName;
  final Color color;

  const _AggregateSiteChip({required this.siteName, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        siteName,
        style: TextStyle(
          color: _onAggregateSiteColor(color),
          fontWeight: FontWeight.w600,
          fontSize: 10,
          height: 1.1,
        ),
      ),
    );
  }
}

// 自定义左滑组件，支持固定显示按钮
class _SwipeableItem extends StatefulWidget {
  final Widget child;
  final List<Widget> Function(BuildContext context, VoidCallback close)
  actionBuilder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool isAggregateMode;

  const _SwipeableItem({
    required this.child,
    required this.actionBuilder,
    required this.isAggregateMode,
    this.onTap,
    this.onLongPress,
  });

  @override
  State<_SwipeableItem> createState() => _SwipeableItemState();
}

class _SwipeableItemState extends State<_SwipeableItem>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  double _dragExtent = 0;
  bool _isOpen = false;

  // 缓存 actions 列表以在拖拽回调中使用
  List<Widget> _actions = [];

  // 计算动作按钮的总宽度
  double get _actionsWidth {
    if (_actions.isEmpty) return 0;
    return _actions.length * 64.0; // 每个按钮60px + 4px间距
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 250),
      vsync: this,
    );
    _animation = Tween<double>(
      begin: 0,
      end: 0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));

    // 添加动画监听器，只添加一次
    _animation.addListener(_updateDragExtent);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateActions();
  }

  @override
  void didUpdateWidget(_SwipeableItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateActions();
  }

  void _updateActions() {
    _actions = widget.actionBuilder(context, _close);
  }

  @override
  void dispose() {
    _animation.removeListener(_updateDragExtent);
    _controller.dispose();
    super.dispose();
  }

  void _updateDragExtent() {
    setState(() {
      _dragExtent = _animation.value;
    });
  }

  void _handleDragStart(DragStartDetails details) {
    _controller.stop();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_actions.isEmpty) return;

    final delta = details.primaryDelta ?? 0;
    final newDragExtent = _dragExtent + delta;

    // 限制拖拽范围：向左滑动为负值，最大滑动距离为按钮宽度
    setState(() {
      _dragExtent = newDragExtent.clamp(-_actionsWidth, 0);
    });
  }

  void _handleDragEnd(DragEndDetails details) {
    if (_actions.isEmpty) return;

    final velocity = details.primaryVelocity ?? 0;
    final threshold = _actionsWidth * 0.3;

    // 判断是否应该打开或关闭
    bool shouldOpen = false;

    if (velocity < -300) {
      // 快速向左滑动，打开
      shouldOpen = true;
    } else if (velocity > 300) {
      // 快速向右滑动，关闭
      shouldOpen = false;
    } else {
      // 根据滑动距离判断
      shouldOpen = _dragExtent.abs() > threshold;
    }

    _animateToPosition(shouldOpen);
  }

  void _animateToPosition(bool open) {
    _isOpen = open;
    final targetExtent = open ? -_actionsWidth : 0.0;

    // 如果目标位置和当前位置相同，不需要动画
    if ((_dragExtent - targetExtent).abs() < 0.1) {
      setState(() {
        _dragExtent = targetExtent;
      });
      return;
    }

    // 重新创建动画，避免状态冲突
    _animation = Tween<double>(
      begin: _dragExtent,
      end: targetExtent,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));

    // 重置并启动动画
    _controller.reset();
    _controller.forward();
  }

  void _close() {
    if (_isOpen) {
      _animateToPosition(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        if (_isOpen) {
          _close();
        } else {
          widget.onTap?.call();
        }
      },
      onLongPress: _isOpen ? null : widget.onLongPress,
      onHorizontalDragStart: _handleDragStart,
      onHorizontalDragUpdate: _handleDragUpdate,
      onHorizontalDragEnd: _handleDragEnd,
      child: Container(
        margin: widget.isAggregateMode
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 2, vertical: 0),
        child: ClipRect(
          child: Stack(
            children: [
              // 背景动作按钮
              if (_actions.isNotEmpty)
                Positioned(
                  right: -_actionsWidth + _dragExtent.abs(),
                  top: 0,
                  bottom: 0,
                  width: _actionsWidth,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: _actions,
                  ),
                ),
              // 主要内容
              Transform.translate(
                offset: Offset(_dragExtent, 0),
                child: widget.child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  final TagType tag;
  final bool homeFeed;

  const _TagChip({required this.tag, required this.homeFeed});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: tag.color,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        tag.content,
        style: TextStyle(
          color: homeFeed && tag.color.computeLuminance() > 0.18
              ? Colors.black
              : Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w500,
          height: 1.1,
        ),
      ),
    );
  }
}

class _CatalogLabelChip extends StatelessWidget {
  const _CatalogLabelChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colors.onSecondaryContainer,
          fontSize: 10,
          fontWeight: FontWeight.w500,
          height: 1.1,
        ),
      ),
    );
  }
}

class _TopTagIcon extends StatelessWidget {
  const _TopTagIcon();

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: math.pi / 4,
      child: Icon(
        Icons.push_pin,
        size: 14,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
