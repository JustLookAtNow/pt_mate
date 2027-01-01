import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_models.dart';
import '../services/site_config_service.dart';
import '../services/storage/storage_service.dart';
import '../utils/screen_utils.dart';
import '../services/theme/pigeon_motion.dart';
import '../services/theme/app_tokens.dart';
import 'pigeon_transitions.dart';
import 'pigeon.dart';
import 'pigeon_search_field.dart';
import 'site_appearance.dart';

class SiteSelectionDialog extends StatefulWidget {
  final List<SiteConfig> sites;
  final String activeSiteId;

  const SiteSelectionDialog({
    super.key,
    required this.sites,
    required this.activeSiteId,
  });

  static Future<String?> show(
    BuildContext context, {
    required List<SiteConfig> sites,
    required String activeSiteId,
  }) {
    final picker = SiteSelectionDialog(
      sites: sites,
      activeSiteId: activeSiteId,
    );
    if (ScreenUtils.isLargeScreen(context)) {
      return showPigeonDialog<String>(context: context, builder: (_) => picker);
    }
    return showModalBottomSheet<String>(
      context: context,
      sheetAnimationStyle: PigeonMotion.sheet(context),
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(),
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: picker,
      ),
    );
  }

  @override
  State<SiteSelectionDialog> createState() => _SiteSelectionDialogState();
}

class _SiteSelectionDialogState extends State<SiteSelectionDialog> {
  String get _selectedSiteId => widget.activeSiteId;
  late TextEditingController _searchController;
  late List<SiteConfig> _filteredSites;
  bool _isGridView = true;

  static const _gridSpacing = 10.0;
  static const _listSpacing = 1.0;

  int _gridColumns(bool desktop) => desktop ? 5 : 3;
  double _gridHeight(bool desktop, double viewport) {
    final rows = desktop ? 3 : 4;
    final available = viewport - 18 - (rows - 1) * _gridSpacing;
    return (available / rows).clamp(95.0, 124.0);
  }

  double _listHeight(bool desktop) => desktop ? 52 : 48;
  Map<String, HealthStatus> _healthStatuses = {};
  late ScrollController _scrollController;
  final Map<String, GlobalKey> _siteItemKeys = {};

  final Map<String, String> _logoPathCache = {};
  final Map<String, Future<String>> _logoPathFutureCache = {};

  Future<String> _resolveLogoPath(SiteConfig site) async {
    final cached = _logoPathCache[site.id];
    if (cached != null && cached.isNotEmpty) return cached;

    String path = 'assets/sites_icon/_default_nexusphp.png';
    try {
      final template = await SiteConfigService.getTemplateById(
        site.templateId,
        site.siteType,
      );
      final logo = template?.logo;
      if (logo != null && logo.isNotEmpty) {
        final lower = logo.toLowerCase();
        path = lower.endsWith('.png')
            ? logo
            : (logo.contains('.')
                  ? '${logo.substring(0, logo.lastIndexOf('.'))}.png'
                  : logo);
      }
    } catch (_) {}

    _logoPathCache[site.id] = path;
    return path;
  }

  Future<String> _getLogoPathFuture(SiteConfig site) {
    final cached = _logoPathCache[site.id];
    if (cached != null && cached.isNotEmpty) {
      return SynchronousFuture<String>(cached);
    }

    return _logoPathFutureCache.putIfAbsent(
      site.id,
      () => _resolveLogoPath(site),
    );
  }

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _filteredSites = widget.sites;
    _scrollController = ScrollController();
    _loadHealthStatuses();

    // 在首帧渲染后滚动到当前选中的站点
    _scheduleScrollToActiveSite();
  }

  void _scheduleScrollToActiveSite() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActiveSite());
  }

  GlobalKey _itemKeyForSite(String siteId) {
    return _siteItemKeys.putIfAbsent(
      siteId,
      () => GlobalKey(debugLabel: 'site-item-$siteId'),
    );
  }

  double _alignmentForItem(BuildContext itemContext) {
    final itemBox = itemContext.findRenderObject() as RenderBox?;
    final itemHeight = itemBox?.size.height ?? 0.0;
    final viewportHeight = _scrollController.hasClients
        ? _scrollController.position.viewportDimension
        : 0.0;

    if (viewportHeight <= 0 ||
        itemHeight <= 0 ||
        itemHeight >= viewportHeight) {
      return _isGridView ? 0.12 : 0.06;
    }

    final desiredTopInset = _isGridView
        ? viewportHeight * 0.16
        : viewportHeight * 0.08;
    final travelRange = viewportHeight - itemHeight;
    return (desiredTopInset / travelRange).clamp(0.0, 1.0);
  }

  void _ensureActiveSiteVisible(BuildContext itemContext) {
    Scrollable.ensureVisible(
      itemContext,
      duration: PigeonMotion.duration(itemContext, PigeonMotion.enter),
      curve: PigeonMotion.easeOut,
      alignment: _alignmentForItem(itemContext),
      alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
    );
  }

  void _scrollToActiveSite() {
    if (!mounted || _selectedSiteId.isEmpty || !_scrollController.hasClients) {
      return;
    }

    final index = _filteredSites.indexWhere((s) => s.id == _selectedSiteId);
    if (index == -1) return;

    final isLargeScreen = ScreenUtils.isLargeScreen(context);
    // Jump near a lazily built item before aligning it in the viewport.
    final roughOffset = _isGridView
        ? (index ~/ _gridColumns(isLargeScreen)) *
              (_gridHeight(
                    isLargeScreen,
                    _scrollController.position.viewportDimension,
                  ) +
                  _gridSpacing)
        : index * (_listHeight(isLargeScreen) + _listSpacing);

    final directContext = _siteItemKeys[_selectedSiteId]?.currentContext;
    if (directContext != null) {
      _ensureActiveSiteVisible(directContext);
      return;
    }

    final position = _scrollController.position;
    final clampedOffset = roughOffset.clamp(0.0, position.maxScrollExtent);
    _scrollController.jumpTo(clampedOffset);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final itemContext = _siteItemKeys[_selectedSiteId]?.currentContext;
      if (itemContext == null) return;
      _ensureActiveSiteVisible(itemContext);
    });
  }

  void _refreshVisibleKeys() {
    final visibleSiteIds = _filteredSites.map((s) => s.id).toSet();
    _siteItemKeys.removeWhere((siteId, _) => !visibleSiteIds.contains(siteId));
  }

  void _handleViewModeChanged(bool nextGridView) {
    if (_isGridView == nextGridView) return;
    setState(() => _isGridView = nextGridView);
    _scheduleScrollToActiveSite();
  }

  Future<void> _loadHealthStatuses() async {
    final map = await StorageService.instance.loadHealthStatuses();
    if (mounted) {
      setState(() {
        _healthStatuses = map.map(
          (siteId, json) => MapEntry(siteId, HealthStatus.fromJson(json)),
        );
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<SiteConfig> _sitesMatching(String keyword) {
    if (keyword.isEmpty) return widget.sites;
    final query = keyword.toLowerCase();
    return widget.sites.where((site) {
      return site.name.toLowerCase().contains(query) ||
          site.baseUrl.toLowerCase().contains(query);
    }).toList();
  }

  void _filterSites(String keyword) {
    setState(() {
      _filteredSites = _sitesMatching(keyword);
      _refreshVisibleKeys();
    });
  }

  @override
  void didUpdateWidget(covariant SiteSelectionDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.sites, widget.sites)) {
      _filteredSites = _sitesMatching(_searchController.text);
      _refreshVisibleKeys();
    }
    if (oldWidget.activeSiteId != widget.activeSiteId) {
      _scheduleScrollToActiveSite();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = ScreenUtils.isLargeScreen(context);
    final padding = desktop ? 24.0 : 16.0;
    final content = SafeArea(
      top: false,
      child: Column(
        children: [
          if (!desktop)
            Container(
              width: 44,
              height: 5,
              margin: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(padding, desktop ? 16 : 6, padding, 8),
            child: Row(
              children: [
                Text(
                  '切换站点',
                  style: TextStyle(
                    color: theme.colorScheme.onSurface,
                    fontSize: desktop ? 25 : 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Image.asset(
                      'assets/pigeon/trail.webp',
                      color: theme.brightness == Brightness.light
                          ? const Color(0xffffa414)
                          : null,
                      colorBlendMode: BlendMode.modulate,
                      width: desktop ? 165 : 119,
                      height: 44,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: '关闭',
                  style: IconButton.styleFrom(
                    foregroundColor: theme.colorScheme.onSurface,
                    backgroundColor: theme.colorScheme.surfaceContainerHigh,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 21),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(padding, 0, padding, 16),
            child: _buildToolbar(),
          ),
          Expanded(
            child: _filteredSites.isEmpty
                ? const Center(child: Text('未找到匹配的站点'))
                : Padding(
                    padding: EdgeInsets.symmetric(horizontal: padding),
                    child: PigeonFadeIn(
                      key: ValueKey(_isGridView),
                      child: _buildSites(desktop),
                    ),
                  ),
          ),
        ],
      ),
    );
    if (desktop) {
      return Dialog(
        constraints: const BoxConstraints(maxWidth: 766),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        backgroundColor: theme.scaffoldBackgroundColor,
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: 766, height: 526, child: content),
      );
    }
    return Material(
      color: theme.scaffoldBackgroundColor,
      clipBehavior: Clip.antiAlias,
      shape: theme.bottomSheetTheme.shape,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .79,
        child: content,
      ),
    );
  }

  Widget _buildToolbar() {
    final colors = Theme.of(context).colorScheme;

    return Row(
      children: [
        Expanded(
          child: PigeonSearchField(
            controller: _searchController,
            hint: '搜索站点名称或网址',
            onChanged: _filterSites,
          ),
        ),
        const SizedBox(width: 9),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildToggleButton(Icons.grid_view_rounded, '网格视图', true),
                _buildToggleButton(Icons.format_list_bulleted, '列表视图', false),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildToggleButton(IconData icon, String label, bool grid) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      isSelected: _isGridView == grid,
      tooltip: label,
      onPressed: () => _handleViewModeChanged(grid),
      icon: Icon(icon, size: 19),
      style:
          IconButton.styleFrom(
            minimumSize: const Size(48, 44),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ).copyWith(
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? PigeonPalette.ink
                  : colors.onSurfaceVariant,
            ),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? PigeonPalette.gold
                  : Colors.transparent,
            ),
          ),
    );
  }

  Widget _buildSites(bool desktop) {
    if (_isGridView) {
      return LayoutBuilder(
        builder: (context, bounds) => GridView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.only(bottom: 18),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: _gridColumns(desktop),
            mainAxisSpacing: _gridSpacing,
            crossAxisSpacing: _gridSpacing,
            mainAxisExtent: _gridHeight(desktop, bounds.maxHeight),
          ),
          itemCount: _filteredSites.length,
          itemBuilder: (_, index) => _buildTile(_filteredSites[index], desktop),
        ),
      );
    }

    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: ListView.separated(
        controller: _scrollController,
        padding: EdgeInsets.zero,
        itemCount: _filteredSites.length,
        separatorBuilder: (_, _) =>
            const Divider(height: _listSpacing, indent: 12, endIndent: 12),
        itemBuilder: (context, index) => SizedBox(
          height: _listHeight(desktop),
          child: _buildTile(_filteredSites[index], desktop),
        ),
      ),
    );
  }

  Widget _buildTile(SiteConfig site, bool desktop) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = site.id == _selectedSiteId;
    final health = site.requiresReauthorization
        ? SiteConnectionState.warning
        : SiteConnectionState.fromHealth(_healthStatuses[site.id]);
    final paper = colors.surfaceContainerLowest;
    final radius = BorderRadius.circular(_isGridView ? 16 : 12);
    return Semantics(
      key: _itemKeyForSite(site.id),
      button: true,
      selected: selected,
      value: site.requiresReauthorization ? '待重新授权' : health.label,
      child: PigeonPress(
        scale: _isGridView ? .96 : .985,
        child: Material(
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: selected && _isGridView
                ? const BorderSide(color: PigeonPalette.gold, width: 1.6)
                : _isGridView && theme.brightness == Brightness.dark
                ? BorderSide(color: colors.outlineVariant)
                : BorderSide.none,
          ),
          color: selected ? PigeonPalette.selectedPaper(paper) : paper,
          elevation: _isGridView ? 2 : 0,
          shadowColor: theme.cardTheme.shadowColor,
          surfaceTintColor: Colors.transparent,
          child: InkWell(
            borderRadius: radius,
            onTap: () => Navigator.of(context).pop(site.id),
            child: _isGridView
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildGridContent(site, selected, desktop),
                      Positioned(
                        top: 6,
                        left: 6,
                        child: _buildHealthMark(health),
                      ),
                      if (selected)
                        const Positioned(
                          top: 5,
                          right: 5,
                          child: PigeonCheck(size: 19),
                        ),
                    ],
                  )
                : _buildListContent(site, selected, desktop, health),
          ),
        ),
      ),
    );
  }

  Widget _buildGridContent(SiteConfig site, bool selected, bool desktop) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(5, 10, 5, 4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _buildSiteLogo(site, desktop ? 50 : 43),
          const SizedBox(height: 6),
          _buildSiteName(site, selected, desktop ? 15 : 14),
        ],
      ),
    );
  }

  Widget _buildListContent(
    SiteConfig site,
    bool selected,
    bool desktop,
    SiteConnectionState health,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          _buildSiteLogo(site, 34),
          const SizedBox(width: 10),
          Expanded(child: _buildSiteName(site, selected, 15)),
          if (desktop)
            Expanded(
              child: Text(
                site.baseUrl
                    .replaceFirst(RegExp(r'^https?://'), '')
                    .replaceFirst(RegExp(r'/$'), ''),
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          const SizedBox(width: 8),
          _buildHealthMark(health),
          const SizedBox(width: 4),
          ExcludeSemantics(
            child: Text(
              site.requiresReauthorization ? '待重新授权' : health.label,
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 14),
          if (selected) const PigeonCheck() else const SizedBox(width: 20),
        ],
      ),
    );
  }

  Widget _buildSiteName(SiteConfig site, bool selected, double size) {
    final colors = Theme.of(context).colorScheme;
    return Text(
      site.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.onSurface,
        fontSize: size,
        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
      ),
    );
  }

  Widget _buildHealthMark(SiteConnectionState health) {
    final colors = Theme.of(context).colorScheme;
    final foreground = health.foreground(context);
    final fill = siteTint(colors.surface, foreground, 0.13);
    final isHollow =
        health == SiteConnectionState.offline ||
        health == SiteConnectionState.unknown;
    return Container(
      width: 15,
      height: 15,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
      child: Container(
        width: 8,
        height: 8,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isHollow ? null : foreground,
          shape: BoxShape.circle,
          border: isHollow ? Border.all(color: foreground, width: 1.3) : null,
        ),
        child: switch (health) {
          SiteConnectionState.error => ColoredBox(
            color: fill,
            child: const SizedBox(width: 4, height: 1.2),
          ),
          SiteConnectionState.warning => DecoratedBox(
            decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
            child: const SizedBox.square(dimension: 3),
          ),
          _ => null,
        },
      ),
    );
  }

  Widget _buildSiteLogo(SiteConfig site, double size) {
    final colors = Theme.of(context).colorScheme;
    final accent = site.siteColor == null
        ? colors.primary
        : Color(site.siteColor!);

    Widget placeholder() =>
        Icon(Icons.dns, size: size * 0.58, color: colors.onSurfaceVariant);

    Widget image(String path) => ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.asset(
        path,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => placeholder(),
      ),
    );

    final cached = _logoPathCache[site.id];
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.15),
      decoration: BoxDecoration(
        color: siteTint(colors.surface, accent, 0.13),
        borderRadius: BorderRadius.circular(size / 2),
      ),
      child: cached != null
          ? image(cached)
          : FutureBuilder<String>(
              future: _getLogoPathFuture(site),
              builder: (_, snapshot) =>
                  snapshot.hasData ? image(snapshot.data!) : placeholder(),
            ),
    );
  }
}
