import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_models.dart';
import '../services/site_config_service.dart';
import '../services/storage/storage_service.dart';
import '../utils/screen_utils.dart';
import 'app_accent.dart';
import 'site_appearance.dart';

class SiteSelectionDialog extends StatefulWidget {
  final List<SiteConfig> sites;
  final String activeSiteId;

  const SiteSelectionDialog({
    super.key,
    required this.sites,
    required this.activeSiteId,
  });

  @override
  State<SiteSelectionDialog> createState() => _SiteSelectionDialogState();
}

class _SiteSelectionDialogState extends State<SiteSelectionDialog> {
  String get _selectedSiteId => widget.activeSiteId;
  late TextEditingController _searchController;
  late List<SiteConfig> _filteredSites;
  bool _isGridView = true;

  static const _gridSpacing = 10.0;
  static const _listSpacing = 7.0;

  int _gridColumns(bool desktop) => desktop ? 5 : 3;
  double _gridHeight(bool desktop) => desktop ? 103 : 87;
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
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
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
              (_gridHeight(isLargeScreen) + _gridSpacing)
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
    final colors = Theme.of(context).colorScheme;
    final desktop = ScreenUtils.isLargeScreen(context);
    final padding = desktop ? 24.0 : 16.0;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      backgroundColor: colors.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      child: SizedBox(
        width: desktop ? 766 : size.width,
        height: desktop ? 526 : 548,
        child: Column(
          children: [
            _buildHeader(padding, desktop),
            Padding(
              padding: EdgeInsets.fromLTRB(padding, 15, padding, 14),
              child: _buildToolbar(),
            ),
            Expanded(
              child: _filteredSites.isEmpty
                  ? Center(child: Text('未找到匹配的站点'))
                  : Padding(
                      padding: EdgeInsets.fromLTRB(padding, 0, padding, 22),
                      child: _buildSites(desktop),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(double padding, bool desktop) {
    final theme = Theme.of(context);
    const foreground = AppAccentBanner.foreground;
    return AppAccentBanner(
      child: SizedBox(
        height: desktop ? 82 : 69,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: padding),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  color: foreground.withValues(alpha: 0.13),
                  border: Border.all(color: foreground.withValues(alpha: 0.23)),
                ),
                child: const Icon(Icons.swap_horiz, color: foreground),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '切换站点',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.bold,
                    fontSize: desktop ? 25 : 22,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: '关闭',
                icon: const Icon(Icons.close, size: 20),
                style: IconButton.styleFrom(
                  foregroundColor: foreground,
                  backgroundColor: foreground.withValues(alpha: 0.13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolbar() {
    final colors = Theme.of(context).colorScheme;
    final surface = colors.surfaceContainerLowest;
    final fill = siteTint(surface, colors.primary, 0.06);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: BorderSide(color: colors.outlineVariant),
    );
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _searchController,
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
            onChanged: _filterSites,
            style: Theme.of(context).textTheme.bodyMedium,
            decoration: InputDecoration(
              hintText: '搜索站点名称或网址',
              prefixIcon: Icon(Icons.search, size: 19, color: colors.primary),
              prefixIconConstraints: const BoxConstraints(minWidth: 38),
              filled: true,
              fillColor: fill,
              isDense: true,
              border: border,
              enabledBorder: border.copyWith(
                borderSide: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 13,
              ),
            ),
          ),
        ),
        const SizedBox(width: 9),
        DecoratedBox(
          decoration: BoxDecoration(
            color: siteTint(surface, colors.primary, 0.10),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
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
            minimumSize: const Size(38, 38),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ).copyWith(
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? colors.onPrimary
                  : colors.primary,
            ),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? colors.primary
                  : Colors.transparent,
            ),
          ),
    );
  }

  Widget _buildSites(bool desktop) {
    if (_isGridView) {
      return GridView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.only(bottom: 18),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: _gridColumns(desktop),
          mainAxisSpacing: _gridSpacing,
          crossAxisSpacing: _gridSpacing,
          mainAxisExtent: _gridHeight(desktop),
        ),
        itemCount: _filteredSites.length,
        itemBuilder: (_, index) => _buildTile(_filteredSites[index], desktop),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.only(bottom: 12),
      itemExtent: _listHeight(desktop) + _listSpacing,
      itemCount: _filteredSites.length,
      itemBuilder: (_, index) => Padding(
        padding: const EdgeInsets.only(bottom: _listSpacing),
        child: _buildTile(_filteredSites[index], desktop),
      ),
    );
  }

  Widget _buildTile(SiteConfig site, bool desktop) {
    final colors = Theme.of(context).colorScheme;
    final selected = site.id == _selectedSiteId;
    final health = SiteConnectionState.fromHealth(_healthStatuses[site.id]);
    final radius = BorderRadius.circular(12);
    return Semantics(
      key: _itemKeyForSite(site.id),
      button: true,
      selected: selected,
      value: health.label,
      child: Material(
        color: siteTint(
          colors.surfaceContainerLowest,
          colors.primary,
          selected ? 0.13 : 0.04,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected
                ? colors.primary.withValues(alpha: 0.65)
                : colors.outlineVariant.withValues(alpha: 0.55),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: () => Navigator.of(context).pop(site.id),
          borderRadius: radius,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.25,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_isGridView)
                  _buildGridContent(site, selected, desktop)
                else
                  _buildListContent(site, selected, desktop),
                Positioned(top: 6, left: 6, child: _buildHealthMark(health)),
                if (selected)
                  Positioned(
                    top: 5,
                    right: 5,
                    child: Icon(
                      Icons.check_circle,
                      color: colors.primary,
                      size: 18,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGridContent(SiteConfig site, bool selected, bool desktop) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(5, 9, 5, 4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _buildSiteLogo(site, desktop ? 42 : 34),
          const SizedBox(height: 6),
          _buildSiteName(site, selected, desktop ? 14 : 12.5),
        ],
      ),
    );
  }

  Widget _buildListContent(SiteConfig site, bool selected, bool desktop) {
    final colors = Theme.of(context).colorScheme;
    final name = _buildSiteName(site, selected, desktop ? 14 : 13);
    final address = Text(
      site.baseUrl
          .replaceFirst(RegExp(r'^https?://'), '')
          .replaceFirst(RegExp(r'/$'), ''),
      style: TextStyle(
        color: colors.onSurfaceVariant,
        fontSize: desktop ? 12 : 11,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: desktop ? TextAlign.right : TextAlign.left,
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 25, end: 38),
      child: Row(
        children: [
          _buildSiteLogo(site, desktop ? 34 : 30, round: false),
          const SizedBox(width: 9),
          if (desktop) ...[
            Expanded(child: name),
            const SizedBox(width: 12),
            Expanded(child: address),
          ] else
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, address],
              ),
            ),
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
        color: selected ? colors.primary : colors.onSurface,
        fontSize: size,
        fontWeight: selected ? FontWeight.bold : FontWeight.w500,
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

  Widget _buildSiteLogo(SiteConfig site, double size, {bool round = true}) {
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
        borderRadius: BorderRadius.circular(round ? size / 2 : 9),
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
