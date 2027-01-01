import '../utils/screen_utils.dart';

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/app_models.dart';
import '../services/settings/display_settings_manager.dart';
import '../services/storage/storage_service.dart';
import '../services/theme/app_tokens.dart';
import '../services/theme/pigeon_motion.dart';

import 'dart:math' as math;

import '../utils/format.dart';
import 'cached_network_image.dart';
import 'full_screen_image_viewer.dart';
import 'pigeon.dart';
import 'pigeon_swipe_menu.dart';
import 'pigeon_transitions.dart';
import 'torrent_cover_caption.dart';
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

enum TorrentListPresentation { standard, homeCard }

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
  final ValueChanged<Uint8List?>? onCoverTap;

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
    final homeCard = presentation == TorrentListPresentation.homeCard;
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
    final dark = colorScheme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(homeCard ? 16 : 12);
    final cardBorderColor = aggregateSiteColor != null
        ? aggregateSiteColor.withValues(alpha: isSelected ? 0.85 : 0.65)
        : isSelected
        ? PigeonPalette.gold
        : homeCard
        ? (dark ? PigeonPalette.nightEdge : Colors.transparent)
        : colorScheme.outline.withValues(alpha: 0.15);
    final cardBorderWidth = aggregateSiteColor != null && isSelected
        ? 1.5
        : 1.0;
    final paper = homeCard
        ? Theme.of(context).cardTheme.color ??
              colorScheme.surfaceContainerLowest
        : colorScheme.surfaceContainerLow;
    final cardColor = isSelected ? PigeonPalette.selectedPaper(paper) : paper;

    // 构建主要内容
    final card = AnimatedContainer(
      duration: PigeonMotion.duration(context, PigeonMotion.release),
      curve: PigeonMotion.easeOut,
      margin: EdgeInsets.symmetric(
        horizontal: isMobile && homeCard ? 12 : (isMobile ? 4 : 8),
        vertical: homeCard
            ? (isMobile ? 4 : 8)
            : (isCompactDesktopNoCover ? 2 : 3),
      ),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: radius,
        boxShadow: homeCard && !dark
            ? [
                BoxShadow(
                  color:
                      Theme.of(context).extension<PigeonPalette>()?.blue == true
                      ? const Color(0x1a326088)
                      : const Color(0x1a905322),
                  offset: const Offset(0, 2),
                  blurRadius: 8,
                ),
              ]
            : null,
        border: Border.all(color: cardBorderColor, width: cardBorderWidth),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            // 移动端收藏标记
            if (isMobile && !homeCard && torrent.collection)
              Positioned(
                right: 10,
                bottom: 10,
                child: Icon(
                  Icons.favorite,
                  color: context.semanticColors.favorite.withValues(alpha: 0.7),
                  size: 30,
                ),
              ),
            Padding(
              padding: homeCard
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
    );

    // 勾选占用已有的外边距，选择前后标题和统计不换行。
    final mainContent = Semantics(
      selected: isSelectionMode ? isSelected : null,
      child: Stack(
        children: [
          card,
          PositionedDirectional(
            top: 0,
            end: 0,
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: PigeonMotion.duration(context, PigeonMotion.release),
                reverseDuration: PigeonMotion.duration(
                  context,
                  PigeonMotion.press,
                ),
                child: isSelected ? const PigeonCheck(size: 18) : null,
              ),
            ),
          ),
        ],
      ),
    );

    // 移动布局可选择按钮菜单或直接执行双向滑动操作。
    if (isMobile) {
      final canCollect = currentSite?.features.supportCollection ?? true;
      final canDownload = currentSite?.features.supportDownload ?? true;
      final collectionWarning = canCollect ? null : '本站不支持收藏';
      final swipeMode = context
          .select<DisplaySettingsManager, TorrentSwipeMode>(
            (settings) => settings.torrentSwipeMode,
          );
      if (swipeMode == TorrentSwipeMode.swipeActions) {
        return TorrentSwipeActions(
          key: ValueKey('${currentSite?.id}:$siteName:${torrent.id}'),
          enabled: !isSelectionMode,
          collected: torrent.collection,
          onCollection: canCollect ? onToggleCollection : null,
          onDownload: canDownload ? onDownload : null,
          collectionWarning: collectionWarning,
          downloadWarning: canDownload ? null : '本站不支持下载',
          onTap: onTap,
          onLongPress: onLongPress,
          child: PigeonPress(child: mainContent),
        );
      }
      return PigeonSwipeMenu(
        key: ValueKey('${currentSite?.id}:$siteName:${torrent.id}'),
        onTap: onTap,
        onLongPress: onLongPress,
        leftSwipeWarning: isSelectionMode ? null : collectionWarning,
        actions: _buildSwipeActions(context),
        child: mainContent,
      );
    } else {
      // 桌面端直接返回带手势检测的内容（附加右键长按等效功能）
      return GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress,
        child: PigeonPress(
          enabled: onTap != null || onLongPress != null,
          child: mainContent,
        ),
      );
    }
  }

  List<PigeonSwipeAction> _buildSwipeActions(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return [
      if (currentSite?.features.supportCollection ?? true)
        PigeonSwipeAction(
          icon: torrent.collection ? Icons.favorite : Icons.favorite_border,
          label: torrent.collection ? '取消收藏' : '收藏',
          background: colors.surfaceContainerLowest,
          foreground: context.semanticColors.favorite,
          onTap: onToggleCollection,
        ),
      if (currentSite?.features.supportDownload ?? true)
        PigeonSwipeAction(
          icon: Icons.download_outlined,
          label: '下载',
          background: PigeonPalette.orange,
          onTap: onDownload,
        ),
      if (onRetryBatchAction != null)
        PigeonSwipeAction(
          icon: Icons.refresh_rounded,
          label: '重试',
          background: PigeonPalette.gold,
          onTap: onRetryBatchAction,
        ),
    ];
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
  final ValueChanged<Uint8List?>? onCoverTap;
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
    if (!isMobile && presentation == TorrentListPresentation.homeCard) {
      final actions = TorrentActions(
        torrent: torrent,
        currentSite: currentSite,
        onToggleCollection: onToggleCollection,
        onDownload: onDownload,
        homeCard: true,
      );
      return Row(
        children: [
          ?cover,
          Expanded(child: info),
          actions,
        ],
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
                icon: const Icon(Icons.refresh_rounded, size: 14),
                label: const Text('重试'),
              ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final batchStatus = _buildBatchStatus(context);
    final homeCard = presentation == TorrentListPresentation.homeCard;
    final isCompactDesktopNoCover = !isMobile && !showCover && !homeCard;
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(
        left: homeCard && !showCover ? 0 : AppSpacing.sm,
        right: isMobile ? AppSpacing.xs : 0,
        top: isCompactDesktopNoCover ? 0 : 2,
        bottom: isCompactDesktopNoCover ? 0 : 2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TagsRatingRow(
            torrent: torrent,
            homeCard: homeCard,
            bottomSpacing: homeCard ? 4 : (isCompactDesktopNoCover ? 1 : 2),
            ratingBadges:
                (!showCover || (homeCard && !isMobile)) && hasAnyRating
                ? _RatingBadges(
                    torrent: torrent,
                    hasDouban: hasDouban,
                    hasImdb: hasImdb,
                    compact: isMobile,
                    numericOnly: homeCard && isMobile,
                  )
                : null,
          ),
          Tooltip(
            message: torrent.name,
            // 鼠标悬停仍可读完整标题，触屏长按由资源卡处理多选。
            triggerMode: TooltipTriggerMode.manual,
            excludeFromSemantics: true,
            child: Text(
              torrent.name,
              maxLines: isMobile || homeCard ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: homeCard
                    ? colors.onSurface
                    : Theme.of(context).textTheme.titleMedium?.color,
                fontWeight: FontWeight.bold,
                fontSize: homeCard ? 16 : AppFontSize.title,
                height: isCompactDesktopNoCover ? 1.15 : 1.2,
              ),
            ),
          ),
          if (!homeCard || torrent.smallDescr.isNotEmpty) ...[
            SizedBox(height: isCompactDesktopNoCover ? 1 : 2),
            Text(
              torrent.smallDescr,
              maxLines: isMobile || homeCard ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: homeCard ? 14 : AppFontSize.caption,
                fontWeight: homeCard ? FontWeight.w400 : null,
                color: colors.onSurfaceVariant,
                height: isCompactDesktopNoCover ? 1.15 : 1.2,
              ),
            ),
          ],
          SizedBox(height: isCompactDesktopNoCover ? 2 : 4),
          _StatsRow(
            torrent: torrent,
            currentSite: currentSite,
            compact: isCompactDesktopNoCover,
            wrap: homeCard,
            trailing:
                isAggregateMode &&
                    siteName != null &&
                    aggregateSiteColor != null
                ? _AggregateSiteChip(
                    siteName: siteName!,
                    color: aggregateSiteColor!,
                  )
                : homeCard && isMobile && torrent.collection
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

  Widget published(BuildContext context, {bool homeCard = false}) {
    return Text(
      Formatters.formatTorrentCreatedDate(torrent.createdDate),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: homeCard
          ? null
          : TextStyle(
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
      fontSize: wrap ? 12 : AppFontSize.meta,
      fontWeight: wrap ? FontWeight.w500 : null,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      height: compact ? 1.15 : 1.2,
    );
    final date = stats.published(context, homeCard: wrap);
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

  final bool homeCard;
  const _DiscountBadge({required this.torrent, required this.homeCard});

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
    if (homeCard) {
      return _HomeBadge(
        _text(),
        torrent.discount.colorType == DiscountColorType.green
            ? const Color(0xff57dc63)
            : color,
      );
    }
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

  const _RatingBadges({
    required this.torrent,
    required this.hasDouban,
    required this.hasImdb,
    this.compact = false,
    required this.numericOnly,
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

  /// 点击时传递已加载的原图字节，未提供回调时使用内置全屏预览。
  final ValueChanged<Uint8List?>? onTap;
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
    if (widget.presentation == TorrentListPresentation.homeCard) {
      final width = widget.isMobile ? 70.0 : 76.0;
      return Size(width, width / _homeCoverAspectRatio);
    }
    return widget.isMobile
        ? const Size(_mobileCoverWidth, _mobileCoverHeight)
        : const Size(_desktopCoverWidth, _desktopCoverHeight);
  }

  @override
  void didUpdateWidget(TorrentCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.torrent.cover != widget.torrent.cover ||
        oldWidget.currentSite?.baseUrl != widget.currentSite?.baseUrl ||
        oldWidget.currentSite?.cookie != widget.currentSite?.cookie) {
      _imageData = null;
    }
  }

  Future<void> _showCoverPreview(
    BuildContext context,
    Uint8List imageData,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showPigeonDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (context) => FullScreenImageViewer.memory(
        imageData: imageData,
        caption: TorrentCoverCaption(
          title: widget.torrent.name,
          subtitle: widget.torrent.smallDescr,
        ),
      ),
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
    final data = _imageData;
    if (widget.onTap != null) {
      FocusManager.instance.primaryFocus?.unfocus();
      widget.onTap!(data);
      // 仅未加载成功的小图需要跟随画廊重试。
      if (data == null) _reload();
      return;
    }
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
    required this.homeCard,
    required this.torrent,
    required this.bottomSpacing,
    this.ratingBadges,
  });

  final TorrentItem torrent;
  final bool homeCard;
  final double bottomSpacing;
  final Widget? ratingBadges;

  @override
  Widget build(BuildContext context) {
    final visibleTagNames = context.select<DisplaySettingsManager, Set<String>>(
      (settings) => settings.visibleTags,
    );
    final tags = <Widget>[
      if (torrent.isTop) _TopTagIcon(homeCard: homeCard),
      if (torrent.discount != DiscountType.normal)
        _DiscountBadge(torrent: torrent, homeCard: homeCard),
      for (final tag in torrent.tags)
        if (visibleTagNames.contains(tag.name))
          if (homeCard)
            _HomeBadge(tag.content, tag.color)
          else
            _TagChip(tag: tag),
      for (final label in torrent.catalogLabels)
        if (homeCard)
          _HomeBadge(label, const Color(0xff69c7ff))
        else
          _CatalogLabelChip(label: label),
    ];
    final ratings = ratingBadges;
    if (tags.isEmpty && ratings == null) return const SizedBox.shrink();

    if (homeCard && ratings != null) tags.add(ratings);
    final tagsWrap = Wrap(
      spacing: 4,
      runSpacing: homeCard ? 3 : 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: tags,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: bottomSpacing),
      child: homeCard || ratings == null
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
  final bool homeCard;

  const TorrentActions({
    super.key,
    required this.torrent,
    this.currentSite,
    this.onToggleCollection,
    this.onDownload,
    this.compact = false,
    this.homeCard = false,
  });

  ButtonStyle get _compactIconButtonStyle {
    if (homeCard) {
      return IconButton.styleFrom(minimumSize: const Size.square(48));
    }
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
          icon: PigeonAnimatedIcon(
            torrent.collection ? Icons.favorite : Icons.favorite_border,
            color: onToggleCollection == null
                ? null
                : context.semanticColors.favorite,
          ),
          tooltip: torrent.collection ? '取消收藏' : '收藏',
          iconSize: compact ? 18 : 20,
          style: _compactIconButtonStyle,
        ),
      // 下载按钮 - 仅在站点支持下载功能时显示
      if (currentSite?.features.supportDownload ?? true)
        IconButton(
          onPressed: onDownload,
          icon: Icon(
            Icons.download_outlined,
            color: onDownload != null && homeCard
                ? context.semanticColors.favorite
                : null,
          ),
          tooltip: '下载',
          iconSize: compact ? 18 : 20,
          style: _compactIconButtonStyle,
        ),
    ];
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

class _HomeBadge extends StatelessWidget {
  const _HomeBadge(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: label.toUpperCase() == '4K'
            ? const Color(0xffffd338)
            : Color.lerp(Colors.white, color, 0.48),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Color(0xff101e46),
          fontSize: 12,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  final TagType tag;

  const _TagChip({required this.tag});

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
        style: const TextStyle(
          color: Colors.white,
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
  const _TopTagIcon({required this.homeCard});
  final bool homeCard;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: math.pi / 4,
      child: Icon(
        Icons.push_pin,
        size: homeCard ? 17 : 14,
        color: homeCard
            ? const Color(0xffff791b)
            : Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
