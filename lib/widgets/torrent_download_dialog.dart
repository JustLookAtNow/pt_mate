import 'package:material_ui/material_ui.dart';

import '../services/storage/storage_service.dart';
import '../services/downloader/downloader_config.dart';
import '../services/downloader/downloader_service.dart';
import '../services/local_download_service.dart';
import '../pages/downloader_settings_page.dart';
import '../services/theme/app_tokens.dart';
import '../utils/downloader_utils.dart';
import '../utils/screen_utils.dart';
import 'pigeon_dropdown.dart';
import 'pigeon_notice.dart';
import 'pigeon_search_field.dart';

class TorrentDownloadDialog extends StatefulWidget {
  final String? torrentName;
  final String? downloadUrl;
  final int? itemCount; // 批量下载时的项目数量
  final bool? isGazelleSite;
  final bool includesPigGo;

  const TorrentDownloadDialog({
    super.key,
    this.torrentName,
    this.downloadUrl,
    this.itemCount,
    this.isGazelleSite,
    this.includesPigGo = false,
  });

  Future<Map<String, dynamic>?> show(BuildContext context) {
    if (ScreenUtils.isLargeScreen(context)) {
      return showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => this,
      );
    }
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => this,
    );
  }

  @override
  State<TorrentDownloadDialog> createState() => _TorrentDownloadDialogState();
}

class _TorrentDownloadDialogState extends State<TorrentDownloadDialog> {
  List<DownloaderConfig> _clients = [];
  DownloaderConfig? _selectedClient;
  String? _selectedCategory;
  final List<String> _selectedTags = [];
  Map<String, String> _categoryPaths = {};
  final _tagSearch = TextEditingController();
  bool _allTags = false;
  final _savePathCtrl = TextEditingController();

  List<String> _categories = [];
  List<String> _tags = [];
  List<String> _paths = [];
  bool _loading = false;
  String? _error;
  bool _startPaused = false; // 不立即开始（添加后暂停）
  bool _useToken = false; // Gazelle类型站点使用FL Token选项
  bool _downloadToLocal = false; // 是否下载到本地
  String _localDownloadPath = LocalDownloadService.downloadsDisplayPath;
  String _localDownloadHint = '将使用系统保存面板选择保存位置。';

  @override
  void initState() {
    super.initState();
    _loadClients();
    _loadLocalDownloadPath();
  }

  @override
  void dispose() {
    _tagSearch.dispose();
    _savePathCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadClients() async {
    try {
      final clientsData = await StorageService.instance.loadDownloaderConfigs();
      final defaultId = await StorageService.instance.loadDefaultDownloaderId();
      final startPaused = await StorageService.instance
          .loadDefaultDownloadStartPaused();
      final defaultDownloadToLocal = await StorageService.instance
          .loadDefaultDownloadToLocal();

      final clients = clientsData
          .map((data) => DownloaderConfig.fromJson(data))
          .toList();

      if (mounted) {
        setState(() {
          _clients = clients;
          _selectedClient = clients.isNotEmpty
              ? clients.firstWhere(
                  (c) => c.id == defaultId,
                  orElse: () => clients.first,
                )
              : null;
          _downloadToLocal = clients.isEmpty || defaultDownloadToLocal;
          _startPaused = startPaused;
        });

        if (_selectedClient != null) {
          _loadCategoriesTagsAndPaths();
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = '加载下载器列表失败：$e');
    }
  }

  Future<void> _loadLocalDownloadPath() async {
    final service = LocalDownloadService.instance;
    final path = await service.getLocalDownloadDisplayPath();
    final hint = await service.getLocalDownloadHint();
    if (mounted) {
      setState(() {
        _localDownloadPath = path;
        _localDownloadHint = hint;
      });
    }
  }

  Future<void> _loadCategoriesTagsAndPaths() async {
    if (_selectedClient == null) return;

    setState(() => _loading = true);
    try {
      // 优先读取缓存
      final cachedCategories = await StorageService.instance
          .loadDownloaderCategories(_selectedClient!.id);
      final cachedCategoryPaths = await StorageService.instance
          .loadDownloaderCategoryPaths(_selectedClient!.id);
      final cachedTags = await StorageService.instance.loadDownloaderTags(
        _selectedClient!.id,
      );
      final cachedPaths = await StorageService.instance.loadDownloaderPaths(
        _selectedClient!.id,
      );

      if (mounted) {
        setState(() {
          _categories = cachedCategories;
          _categoryPaths = cachedCategoryPaths;
          _tags = cachedTags;
          _paths = cachedPaths;
        });
      }

      // 只有缓存为空时才刷新
      if (cachedCategories.isEmpty ||
          cachedTags.isEmpty ||
          cachedPaths.isEmpty) {
        await _refreshCategoriesTagsAndPaths();
      }
    } catch (e) {
      if (mounted) setState(() => _error = '加载分类标签路径失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshCategoriesTagsAndPaths() async {
    if (_selectedClient == null) return;

    try {
      String? password = await StorageService.instance.loadDownloaderPassword(
        _selectedClient!.id,
      );

      if (password == null || password.isEmpty) {
        password = await _promptPassword(_selectedClient!.name);
        if (password == null) return;
      }

      // 使用统一的下载器服务
      final categoryPaths = await DownloaderService.instance.getCategoryPaths(
        config: _selectedClient!,
        password: password,
      );
      final categories = categoryPaths.keys.toList();
      final tags = await DownloaderService.instance.getTags(
        config: _selectedClient!,
        password: password,
      );
      final paths = await DownloaderService.instance.getPaths(
        config: _selectedClient!,
        password: password,
      );

      // 保存到缓存
      await StorageService.instance.saveDownloaderCategories(
        _selectedClient!.id,
        categories,
        paths: categoryPaths,
      );
      await StorageService.instance.saveDownloaderTags(
        _selectedClient!.id,
        tags,
      );
      await StorageService.instance.saveDownloaderPaths(
        _selectedClient!.id,
        paths,
      );

      if (mounted) {
        setState(() {
          _categories = categories;
          _categoryPaths = categoryPaths;
          if (!categories.contains(_selectedCategory)) _selectedCategory = null;
          _selectedTags.removeWhere((tag) => !tags.contains(tag));
          _tags = tags;
          _paths = paths;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '刷新分类标签路径失败：$e');
    }
  }

  Future<String?> _promptPassword(String clientName) async {
    return await PasswordPromptDialog.show(context, clientName);
  }

  Future<void> _setDownloadToLocal(bool value) async {
    setState(() => _downloadToLocal = value);
    await StorageService.instance.saveDefaultDownloadToLocal(value);
  }

  Future<void> _onSubmit() async {
    // 本地下载模式：直接返回，不需要选择下载器
    if (_downloadToLocal) {
      if (!mounted) return;
      Navigator.pop(context, {
        'downloadToLocal': true,
        'clientConfig': null,
        'password': null,
        'category': null,
        'tags': null,
        'savePath': null,
        'autoTMM': null,
        'startPaused': null,
        'useToken': null,
      });
      return;
    }

    // 远程下载器模式：需要选择下载器
    if (_selectedClient == null) {
      setState(() => _error = '请选择下载器');
      return;
    }

    String? password = await StorageService.instance.loadDownloaderPassword(
      _selectedClient!.id,
    );
    if (password == null || password.isEmpty) {
      if (!mounted) return;
      password = await _promptPassword(_selectedClient!.name);
      if (password == null) return;
    }

    // 只有选择了分类才强制启用自动管理；未选择分类时不传该参数，遵循服务器默认
    final bool? autoTMM =
        (_selectedCategory != null && _selectedCategory!.isNotEmpty)
        ? true
        : null;

    if (!mounted) return;
    Navigator.pop(context, {
      'downloadToLocal': false,
      'clientConfig': _selectedClient!,
      'password': password,
      'category': _selectedCategory,
      'tags': _selectedTags.isEmpty ? null : _selectedTags,
      'savePath': _savePathCtrl.text.trim().isEmpty
          ? null
          : _savePathCtrl.text.trim(),
      'autoTMM': autoTMM,
      'startPaused': _startPaused,
      'useToken': _useToken,
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = ScreenUtils.isLargeScreen(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final batch = widget.itemCount != null;
    final padding = wide ? 24.0 : 18.0;
    final submit = FilledButton.icon(
      onPressed: _downloadToLocal || _selectedClient != null ? _onSubmit : null,
      icon: const Icon(Icons.file_download_outlined),
      label: Text(
        _downloadToLocal
            ? (batch ? '批量保存到本地' : '下载到本地')
            : (batch ? '开始批量下载' : '开始下载'),
      ),
    );
    final panel = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!wide)
          Container(
            width: 38,
            height: 4,
            margin: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(
              color: colors.outlineVariant,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(padding, wide ? 12 : 4, 8, 2),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    if (batch)
                      Expanded(
                        child: Text(
                          '批量下载 · ${widget.itemCount} 项',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: colors.onSurface,
                          ),
                        ),
                      )
                    else ...[
                      Text(
                        '下载种子',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Image.asset(
                          'assets/pigeon/trail.webp',
                          width: 112,
                          height: 38,
                          color: theme.brightness == Brightness.light
                              ? PigeonPalette.orange
                              : null,
                          colorBlendMode: BlendMode.modulate,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: '关闭',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(padding, 4, padding, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!batch && widget.torrentName != null) ...[
                  Row(
                    children: [
                      SizedBox(
                        width: 32,
                        height: 40,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Icon(
                              Icons.insert_drive_file_rounded,
                              size: 38,
                              color: colors.surfaceContainerLow,
                              shadows: const [
                                Shadow(
                                  color: Colors.black26,
                                  blurRadius: 5,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Icon(
                                Icons.arrow_downward_rounded,
                                size: 19,
                                color: PigeonPalette.orange,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Tooltip(
                          message: widget.torrentName!,
                          child: Text(
                            widget.torrentName!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                if (widget.includesPigGo) ...[
                  const Text('猪猪网 API 不显示费用。下载收费种可能扣除站内积分，请先在猪猪网核对。'),
                  const SizedBox(height: 12),
                ],
                if (_error != null)
                  PigeonNotice(
                    kind: NoticeKind.error,
                    message: _error!,
                    onDismiss: () => setState(() => _error = null),
                  ),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: colors.onSurface.withValues(alpha: .065),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [_mode(false), _mode(true)],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (_downloadToLocal) ...[
                  Text(
                    batch
                        ? '将保存 ${widget.itemCount} 个种子文件到 $_localDownloadPath。'
                        : '将保存种子文件到 $_localDownloadPath。',
                  ),
                  const SizedBox(height: 6),
                  Text(_localDownloadHint, style: theme.textTheme.bodySmall),
                ] else if (_clients.isEmpty)
                  TextButton(
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const DownloaderSettingsPage(),
                        ),
                      );
                      if (mounted) await _loadClients();
                    },
                    child: const Text('配置下载器'),
                  )
                else if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.only(right: 16),
                          decoration: BoxDecoration(
                            border: Border(
                              right: BorderSide(color: colors.outlineVariant),
                            ),
                          ),
                          child: _destination(),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: _options(wide)),
                    ],
                  )
                else ...[
                  _destination(),
                  const SizedBox(height: 8),
                  _options(wide),
                ],
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padding, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                style: TextButton.styleFrom(
                  foregroundColor: colors.onSurfaceVariant,
                ),
                child: const Text('取消'),
              ),
              const SizedBox(width: 12),
              if (wide) submit else Expanded(child: submit),
            ],
          ),
        ),
      ],
    );
    if (wide) {
      return Dialog(
        backgroundColor: theme.scaffoldBackgroundColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: SizedBox(width: _downloadToLocal ? 540 : 840, child: panel),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: Material(
          color: theme.scaffoldBackgroundColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          child: SafeArea(top: false, child: panel),
        ),
      ),
    );
  }

  Widget _mode(bool local) {
    final selected = local == _downloadToLocal;
    final foreground = selected
        ? PigeonPalette.ink
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          shape: const StadiumBorder(),
          color: selected ? PigeonPalette.gold : Colors.transparent,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => _setDownloadToLocal(local),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    local ? Icons.save_outlined : Icons.cloud_upload_outlined,
                    color: foreground,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      local ? '下载到本地' : '发送到下载器',
                      style: TextStyle(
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

  Widget _label(String text) => Text(
    text,
    style: Theme.of(context).textTheme.titleSmall
        ?.copyWith(fontWeight: FontWeight.w700),
  );

  Widget _destination() {
    final colors = Theme.of(context).colorScheme;
    final followsCategory =
        _selectedCategory != null && _savePathCtrl.text.trim().isEmpty;
    final categoryPath = _categoryPaths[_selectedCategory];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('下载器'),
        const SizedBox(height: 6),
        PigeonDropdown<DownloaderConfig>(
          initialValue: _selectedClient,
          items: [
            for (final client in _clients)
              DropdownMenuItem(
                value: client,
                child: Row(
                  children: [
                    DownloaderUtils.getDownloaderIcon(client.type, size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            client.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${client.host}:${client.port}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: _loading
              ? null
              : (client) {
                  if (client == null || client == _selectedClient) return;
                  setState(() {
                    _selectedClient = client;
                    _selectedCategory = null;
                    _selectedTags.clear();
                    _tagSearch.clear();
                    _allTags = false;
                    _savePathCtrl.clear();
                    _categories = [];
                    _tags = [];
                    _paths = [];
                    _error = null;
                  });
                  _loadCategoriesTagsAndPaths();
                },
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _label('分类'),
            if (_loading)
              const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              IconButton(
                tooltip: '刷新分类、标签和路径',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () async {
                  setState(() => _loading = true);
                  try {
                    await _refreshCategoriesTagsAndPaths();
                  } finally {
                    if (mounted) setState(() => _loading = false);
                  }
                },
              ),
          ],
        ),
        PigeonDropdown<String?>(
          key: const ValueKey('download-category'),
          dividerAfterFirst: true,
          preferAbove: ScreenUtils.isLargeScreen(context),
          initialValue: _selectedCategory,
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Row(
                children: [
                  Icon(Icons.block, size: 19, color: colors.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Text(
                    '不使用分类',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            for (final cat in _categories)
              DropdownMenuItem<String?>(
                value: cat,
                child: Row(
                  children: [
                    Icon(
                      cat == _selectedCategory
                          ? Icons.folder_rounded
                          : Icons.folder_outlined,
                      color: cat == _selectedCategory
                          ? PigeonPalette.orange
                          : colors.onSurfaceVariant,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        cat,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: (cat) => setState(() => _selectedCategory = cat),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _label('保存路径'),
            const SizedBox(width: 8),
            if (followsCategory)
              Text(
                '跟随分类',
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
              ),
          ],
        ),
        const SizedBox(height: 6),
        PigeonMenu(
          items: [
            for (final path in _paths)
              Row(
                children: [
                  const Icon(Icons.folder_open_outlined, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      path,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
          ],
          selectedIndex: _paths.indexOf(_savePathCtrl.text),
          onSelected: (index) =>
              setState(() => _savePathCtrl.text = _paths[index]),
          builder: (context, toggle, open) => TextField(
            controller: _savePathCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: followsCategory
                  ? (categoryPath?.isNotEmpty == true ? categoryPath : '使用分类路径')
                  : '留空使用默认路径',
              suffixIcon: toggle == null
                  ? null
                  : IconButton(
                      tooltip: '选择已有路径',
                      onPressed: toggle,
                      icon: Icon(
                        open ? Icons.expand_less : Icons.folder_open_outlined,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _options(bool wide) {
    final expanded = wide || _allTags;
    final tags = expanded
        ? _tags
              .where(
                (t) => t.toLowerCase().contains(
                  _tagSearch.text.trim().toLowerCase(),
                ),
              )
              .toList()
        : [..._selectedTags, ..._tags.where((t) => !_selectedTags.contains(t))];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _label('标签'),
            const SizedBox(width: 8),
            if (_selectedTags.isNotEmpty)
              Text(
                '已选 ${_selectedTags.length}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const Spacer(),
            if (!wide && _tags.length > 1)
              TextButton(
                onPressed: () => setState(() {
                  _allTags = !_allTags;
                  _tagSearch.clear();
                }),
                child: Text(expanded ? '收起' : '全部 ${_tags.length} 个 ›'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (expanded && _tags.isNotEmpty) ...[
          PigeonSearchField(
            controller: _tagSearch,
            hint: '搜索标签',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
        ],
        if (tags.isEmpty)
          Text(_tags.isEmpty ? '暂无可用标签' : '无匹配标签')
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: expanded ? 196 : 96),
            child: SingleChildScrollView(
              primary: false,
              child: Wrap(
                spacing: 6,
                children: [
                  for (final tag in tags)
                    SizedBox(
                      height: 48,
                      child: FilterChip(
                        visualDensity: VisualDensity.standard,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        showCheckmark: true,
                        checkmarkColor: Theme.of(context).colorScheme.onSurface,
                        labelStyle: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        label: Text(
                          tag,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: _selectedTags.contains(tag),
                        selectedColor: Color.lerp(
                          Theme.of(context).colorScheme.surfaceContainerLow,
                          PigeonPalette.gold,
                          .48,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            _selectedTags.add(tag);
                          } else {
                            _selectedTags.remove(tag);
                          }
                        }),
                      ),
                    ),
                ],
              ),
            ),
          ),
        Row(
          children: [
            Expanded(child: _label('添加后暂停')),
            Switch(
              value: _startPaused,
              onChanged: (val) async {
                setState(() => _startPaused = val);
                await StorageService.instance.saveDefaultDownloadStartPaused(
                  val,
                );
              },
            ),
          ],
        ),
        if (widget.isGazelleSite == true)
          Row(
            children: [
              Expanded(child: _label('使用 FL Token')),
              Switch(
                value: _useToken,
                onChanged: (val) => setState(() => _useToken = val),
              ),
            ],
          ),
      ],
    );
  }
}
