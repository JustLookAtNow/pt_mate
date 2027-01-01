import '../services/theme/pigeon_motion.dart';
import '../widgets/pigeon_transitions.dart';
import '../widgets/pigeon_search_field.dart';

import 'package:material_ui/material_ui.dart';

import 'dart:async';

import '../services/storage/storage_service.dart';
import '../services/downloader/downloader_config.dart';
import '../services/downloader/downloader_service.dart';
import '../services/downloader/downloader_models.dart';
import '../utils/format.dart';

import '../widgets/pigeon.dart';
import '../widgets/pigeon_dropdown.dart';
import '../utils/downloader_utils.dart';
import '../services/theme/app_tokens.dart';
import '../widgets/pigeon_notice.dart';
import '../widgets/responsive_layout.dart';

import 'downloader_settings_page.dart';

import 'package:pt_mate/utils/notification_helper.dart';

import '../utils/screen_utils.dart';

enum SortField {
  name,
  dlSpeed,
  upSpeed,
  addedOn,
  completionOn,
  ratio,
  size,
  progress,
}

/// qBittorrent 用于表示"无限"ETA 的值（100天，单位：秒）
const int kInfinityEtaInSeconds = 8640000;

class DownloadTasksPage extends StatefulWidget {
  const DownloadTasksPage({super.key});

  @override
  State<DownloadTasksPage> createState() => _DownloadTasksPageState();
}

class _DownloadTasksPageState extends State<DownloadTasksPage> {
  Timer? _refreshTimer;
  StreamSubscription<String>? _configChangeSubscription;

  // 状态变量
  bool _isLoading = true;
  ({String title, String? detail, bool configure})? _issue;
  List<DownloadTask> _tasks = [];
  TransferInfo? _transferInfo;
  ServerState? _serverState;
  DownloaderConfig? _downloaderConfig;
  String? _password;
  bool _showAllTasks = false; // 控制是否显示全部任务
  String _searchQuery = ''; // 搜索关键词
  final TextEditingController _searchController = TextEditingController();

  // 排序状态
  SortField _sortField = SortField.addedOn;
  bool _sortAscending = false;

  @override
  void initState() {
    super.initState();
    _loadDownloaderConfig();
    _startAutoRefresh();

    // 监听配置变更
    _configChangeSubscription = DownloaderService.instance.configChangeStream
        .listen((configId) {
          // 当配置发生变更时，重置 client 并重新加载配置
          _resetClient();
          _loadDownloaderConfig();
        });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _configChangeSubscription?.cancel();
    _searchController.dispose();
    _resetClient(); // 清理 client 实例
    super.dispose();
  }

  // 启动自动刷新
  void _startAutoRefresh() {
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (_downloaderConfig != null && _password != null && mounted) {
        _loadTasks(silent: true); // 使用静默模式
      }
    });
  }

  void _setDownloader(DownloaderConfig? config, String? password) {
    if (config?.id != _downloaderConfig?.id || password == null) {
      _tasks = [];
      _transferInfo = null;
      _serverState = null;
    }
    _downloaderConfig = config;
    _password = password;
  }

  // 加载下载器配置
  Future<void> _loadDownloaderConfig() async {
    try {
      final defId = await StorageService.instance.loadDefaultDownloaderId();
      if (defId == null) {
        setState(() {
          _isLoading = false;
          _setDownloader(null, null);
          _issue = (title: '未配置下载器', detail: null, configure: true);
        });
        return;
      }

      final configs = await StorageService.instance.loadDownloaderConfigs();
      final configMap = configs.firstWhere(
        (e) => e['id'] == defId,
        orElse: () =>
            configs.isNotEmpty ? configs.first : throw Exception('未找到默认下载器'),
      );

      final config = DownloaderConfig.fromJson(configMap);
      final password = await StorageService.instance.loadDownloaderPassword(
        config.id,
      );
      if ((password ?? '').isEmpty) {
        setState(() {
          _isLoading = false;
          _setDownloader(config, null);
          _issue = (title: '未保存密码', detail: null, configure: true);
        });
        return;
      }

      setState(() {
        _setDownloader(config, password);
      });

      // 配置更改时重置 client
      _resetClient();

      await _loadTasks();
    } catch (e) {
      if (!mounted) return;
      _reportLoadFailure('加载配置失败', e);
      setState(() {
        _isLoading = false;
        _setDownloader(null, null);
      });
    }
  }

  // 获取或创建 client 实例
  dynamic _getClient() {
    if (_downloaderConfig == null || _password == null) {
      return null;
    }

    // 使用 DownloaderService 的缓存机制（包含配置更新回调）
    return DownloaderService.instance.getClient(
      config: _downloaderConfig!,
      password: _password!,
    );
  }

  /// 重置客户端
  void _resetClient() {
    // 清除 DownloaderService 中的缓存
    if (_downloaderConfig != null) {
      DownloaderService.instance.clearConfigCache(_downloaderConfig!.id);
    }
  }

  // 加载下载任务
  Future<void> _loadTasks({bool silent = false}) async {
    if (_downloaderConfig == null || _password == null) return;

    final downloaderId = _downloaderConfig!.id;
    if (!silent) {
      setState(() {
        _isLoading = _transferInfo == null;
        _issue = null;
      });
    }

    try {
      final client = _getClient();
      if (client == null) return;

      final List<dynamic> futures = await Future.wait([
        client.getTasks(),
        client.getTransferInfo(),
        client.getServerState(),
      ]);

      if (!mounted || _downloaderConfig?.id != downloaderId) return;
      setState(() {
        _tasks = futures[0] as List<DownloadTask>;
        _transferInfo = futures[1] as TransferInfo;
        _serverState = futures[2] as ServerState;
        if (!silent) _isLoading = false;
        _issue = null; // 清除错误信息
      });
    } catch (e) {
      // 静默模式下不更新错误状态，避免干扰用户
      if (!silent && mounted && _downloaderConfig?.id == downloaderId) {
        _reportLoadFailure('加载任务失败', e);
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveLayout(
      currentRoute: '/download_tasks',
      appBar: PigeonHeader(
        title: '下载管理',
        subtitle: TextButton(
          onPressed: _showDownloaderPicker,
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onSurface,
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  _downloaderConfig?.name ?? '切换下载器',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.expand_more, size: 18),
            ],
          ),
        ),
        actions: [_stats()],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _buildSearchAndFilterBar(),
                PigeonReveal(child: _issue == null ? null : _taskNotice()),
                Expanded(child: _buildAllTasksList()),
              ],
            ),
    );
  }

  void _reportLoadFailure(String title, Object error) {
    if (ScreenUtils.isLargeScreen(context)) {
      NotificationHelper.showError(
        context,
        title,
        detail: error.toString(),
        action: (label: '重试', onPressed: _loadDownloaderConfig),
      );
    } else {
      _issue = (title: title, detail: error.toString(), configure: false);
    }
  }

  Widget _taskNotice() {
    final issue = _issue!;
    final configure = issue.configure;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: PigeonNotice(
          kind: configure ? NoticeKind.warning : NoticeKind.error,
          message: issue.title,
          detail: issue.detail,
          onDismiss: () => setState(() => _issue = null),
          action: configure
              ? (
                  label: '去配置',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const DownloaderSettingsPage(),
                        settings: const RouteSettings(
                          name: '/downloader_settings',
                        ),
                      ),
                    );
                  },
                )
              : (label: '重试', onPressed: _loadDownloaderConfig),
        ),
      ),
    );
  }

  // 暂停任务
  Future<void> _pauseTask(String hash) async {
    if (_downloaderConfig == null || _password == null) return;

    try {
      final client = _getClient();
      if (client == null) return;

      await client.pauseTask(hash);

      if (!mounted) return;
      NotificationHelper.showSuccess(context, '任务已暂停');
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '暂停失败: $e');
    }
  }

  // 恢复任务
  Future<void> _resumeTask(String hash) async {
    if (_downloaderConfig == null || _password == null) return;

    try {
      final client = _getClient();
      if (client == null) return;

      await client.resumeTask(hash);
      if (!mounted) return;
      NotificationHelper.showSuccess(context, '任务已启动');
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '恢复失败: $e');
    }
  }

  // 删除任务
  Future<void> _deleteTask(String hash, bool deleteFiles) async {
    if (_downloaderConfig == null || _password == null) return;

    try {
      final client = _getClient();
      if (client == null) return;

      await client.deleteTask(hash, deleteFiles: deleteFiles);

      if (!mounted) return;
      NotificationHelper.showSuccess(
        context,
        deleteFiles ? '已删除任务和文件' : '已删除任务',
      );
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '删除任务失败: $e');
    }
  }

  Widget _stats() {
    final info = _transferInfo;
    final server = _serverState;
    final wide = ScreenUtils.isLargeScreen(context);
    return TextButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const DownloaderSettingsPage(),
          settings: const RouteSettings(name: '/downloader_settings'),
        ),
      ),
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        maximumSize: wide
            ? null
            : Size(MediaQuery.sizeOf(context).width * .43, 72),
        padding: wide ? null : const EdgeInsets.only(left: 4, right: 12),
      ),
      child: info == null || server == null
          ? const Text('下载器设置')
          : Tooltip(
              message:
                  '累计下载 ${Formatters.dataFromBytes(info.dlTotal)}  累计上传 ${Formatters.dataFromBytes(info.upTotal)}',
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '↑ ${Formatters.speedFromBytesPerSec(info.upSpeed)}  ↓ ${Formatters.speedFromBytesPerSec(info.dlSpeed)}\n剩余空间 ${Formatters.dataFromBytes(server.freeSpaceOnDisk)}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildSearchAndFilterBar() {
    final wide = ScreenUtils.isLargeScreen(context);
    final actionStyle = MediaQuery.sizeOf(context).width < 360
        ? FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
          )
        : null;
    final active = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
      children: [
        const Text('仅显示活跃'),
        const SizedBox(width: 8),
        Switch(
          value: !_showAllTasks,
          onChanged: (v) => setState(() => _showAllTasks = !v),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 12),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: PigeonSearchField(
                      controller: _searchController,
                      hint: '搜索任务',
                      onChanged: (v) => setState(() => _searchQuery = v),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清除搜索',
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              MenuAnchor(
                animated: !PigeonMotion.reduced(context),
                menuChildren: [
                  for (final entry in const {
                    SortField.addedOn: '添加时间',
                    SortField.completionOn: '完成时间',
                    SortField.dlSpeed: '下载速度',
                    SortField.upSpeed: '上传速度',
                    SortField.ratio: '分享率',
                    SortField.size: '大小',
                    SortField.progress: '进度',
                    SortField.name: '名称',
                  }.entries)
                    MenuItemButton(
                      onPressed: () => setState(() => _sortField = entry.key),
                      style: pigeonMenuStyle(context, _sortField == entry.key),
                      trailingIcon: _sortField == entry.key
                          ? const PigeonCheck()
                          : null,
                      child: Text(entry.value),
                    ),
                  const Divider(),
                  for (final ascending in [true, false])
                    MenuItemButton(
                      onPressed: () =>
                          setState(() => _sortAscending = ascending),
                      style: pigeonMenuStyle(
                        context,
                        _sortAscending == ascending,
                      ),
                      trailingIcon: _sortAscending == ascending
                          ? const PigeonCheck()
                          : null,
                      child: Text(ascending ? '升序' : '降序'),
                    ),
                ],
                builder: (context, controller, child) => FilledButton.icon(
                  style: actionStyle,
                  onPressed: () => controller.isOpen
                      ? controller.close()
                      : controller.open(),
                  icon: const Icon(Icons.sort_rounded),
                  label: const Text('排序'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: actionStyle,
                onPressed: () {
                  _loadTasks();
                  NotificationHelper.showInfo(context, '刷新任务列表');
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('刷新'),
              ),
              if (wide) ...[const SizedBox(width: 20), active],
            ],
          ),
          if (!wide) active,
        ],
      ),
    );
  }

  Widget _buildAllTasksList() {
    // 首先根据状态过滤任务
    List<DownloadTask> statusFilteredTasks = _showAllTasks
        ? _tasks // 显示全部任务
        : _tasks
              .where(
                (task) =>
                    task.state == DownloadTaskState.downloading ||
                    task.state == DownloadTaskState.uploading ||
                    task.state == DownloadTaskState.pausedDL ||
                    task.state == DownloadTaskState.stalledDL ||
                    task.state == DownloadTaskState.stoppedDL,
              )
              .toList(); // 只显示活跃状态的任务

    // 然后根据搜索关键词过滤任务名称
    final filteredTasks = _searchQuery.isEmpty
        ? statusFilteredTasks
        : statusFilteredTasks
              .where(
                (task) => task.name.toLowerCase().contains(
                  _searchQuery.toLowerCase(),
                ),
              )
              .toList();

    // 排序
    filteredTasks.sort((a, b) {
      int cmp;
      switch (_sortField) {
        case SortField.name:
          cmp = a.name.compareTo(b.name);
          break;
        case SortField.dlSpeed:
          cmp = a.dlspeed.compareTo(b.dlspeed);
          break;
        case SortField.upSpeed:
          cmp = a.upspeed.compareTo(b.upspeed);
          break;
        case SortField.addedOn:
          cmp = a.addedOn.compareTo(b.addedOn);
          break;
        case SortField.completionOn:
          cmp = a.completionOn.compareTo(b.completionOn);
          break;
        case SortField.ratio:
          cmp = a.ratio.compareTo(b.ratio);
          break;
        case SortField.size:
          cmp = a.size.compareTo(b.size);
          break;
        case SortField.progress:
          cmp = a.progress.compareTo(b.progress);
          break;
      }
      return _sortAscending ? cmp : -cmp;
    });

    if (filteredTasks.isEmpty) {
      return const Center(child: Text('没有下载任务'));
    }

    return RefreshIndicator(
      onRefresh: _loadTasks,
      child: DownloadTaskList(
        tasks: filteredTasks,
        onPause: _pauseTask,
        onResume: _resumeTask,
        onDelete: _confirmDelete,
      ),
    );
  }

  void _showDownloaderPicker() async {
    final configMaps = await StorageService.instance.loadDownloaderConfigs();
    if (configMaps.isEmpty) {
      if (mounted) NotificationHelper.showWarning(context, '未配置下载器');
      return;
    }

    final configs = configMaps
        .map((e) => DownloaderConfig.fromJson(e))
        .toList();
    final defaultId = await StorageService.instance.loadDefaultDownloaderId();

    if (!mounted) return;

    showModalBottomSheet(
      sheetAnimationStyle: PigeonMotion.sheet(context),
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      useSafeArea: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(10),
            children: [
              ListTile(
                title: const Text(
                  '切换下载器',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                ),
                trailing: IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(sheetContext),
                ),
              ),
              ...configs.map((config) {
                final isActive = config.id == defaultId;
                return ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  tileColor: isActive
                      ? Color.lerp(
                          Theme.of(context).colorScheme.surfaceContainerLow,
                          PigeonPalette.gold,
                          .23,
                        )
                      : null,
                  leading: DownloaderUtils.getDownloaderIcon(config.type),
                  trailing: isActive ? const PigeonCheck() : null,
                  title: Text(config.name),
                  subtitle: Text('${config.type.displayName} - ${config.host}'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    if (!isActive) {
                      await StorageService.instance.saveDownloaderConfigs(
                        configs,
                        defaultId: config.id,
                      );
                      DownloaderService.instance.notifyConfigChanged(config.id);
                      if (mounted) {
                        NotificationHelper.showInfo(
                          context,
                          '已切换至 ${config.name}',
                        );
                      }
                    }
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  // 确认删除
  void _confirmDelete(DownloadTask task) {
    showPigeonDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除任务'),
        content: const Text('是否同时删除文件？'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _deleteTask(task.hash, false);
            },
            child: const Text('仅任务'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _deleteTask(task.hash, true);
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('同时删除文件'),
          ),
        ],
      ),
    );
  }
}

class DownloadTaskList extends StatelessWidget {
  const DownloadTaskList({
    super.key,
    required this.tasks,
    required this.onPause,
    required this.onResume,
    required this.onDelete,
  });
  final List<DownloadTask> tasks;
  final ValueChanged<String> onPause, onResume;
  final ValueChanged<DownloadTask> onDelete;

  @override
  Widget build(BuildContext context) {
    final wide = ScreenUtils.isLargeScreen(context);
    final list = ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: tasks.length,
      separatorBuilder: (_, _) =>
          wide ? const Divider(height: 1) : const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final task = tasks[index];
        if (wide) return _row(context, task);
        return Card(
          key: ValueKey(task.hash),
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 0, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title(context, task),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          _badge(context, task),
                          const SizedBox(width: 8),
                          Expanded(child: _progress(context, task)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final value in [
                            '${FormatUtil.formatFileSize((task.size * task.progress).round())} / ${FormatUtil.formatFileSize(task.size)}',
                            '↓ ${FormatUtil.formatSpeed(task.dlspeed)}',
                            '↑ ${FormatUtil.formatSpeed(task.upspeed)}',
                          ])
                            Text(value, style: _numbers),
                        ],
                      ),
                    ],
                  ),
                ),
                _actions(context, task),
              ],
            ),
          ),
        );
      },
    );
    if (!wide) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: list,
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final table = Card(
          margin: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: Column(
            children: [
              _row(context, null),
              const Divider(height: 1),
              Expanded(child: list),
            ],
          ),
        );
        if (box.maxWidth >= 820) return table;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: 820, child: table),
        );
      },
    );
  }

  static const _numbers = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  Widget _row(BuildContext context, DownloadTask? task) {
    Widget cell(double width, Widget child) => SizedBox(
      width: width,
      child: Center(child: child),
    );
    return Padding(
      key: ValueKey(task?.hash),
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: task == null ? const Text('名称') : _title(context, task),
          ),
          cell(88, task == null ? const Text('状态') : _badge(context, task)),
          Expanded(
            flex: 4,
            child: task == null ? const Text('进度') : _progress(context, task),
          ),
          for (final value
              in task == null
                  ? ['大小', '下载速度', '上传速度']
                  : [
                      FormatUtil.formatFileSize(task.size),
                      FormatUtil.formatSpeed(task.dlspeed),
                      FormatUtil.formatSpeed(task.upspeed),
                    ])
            SizedBox(
              width: 96,
              child: Text(value, textAlign: TextAlign.end, style: _numbers),
            ),
          cell(
            96,
            task == null
                ? const SizedBox(height: 36, child: Center(child: Text('操作')))
                : _actions(context, task),
          ),
        ],
      ),
    );
  }

  Widget _title(BuildContext context, DownloadTask task) => Tooltip(
    message: task.name,
    child: Text(
      task.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.bold),
    ),
  );

  Widget _badge(BuildContext context, DownloadTask task) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = switch (task.state) {
      DownloadTaskState.uploading ||
      DownloadTaskState.forcedUP ||
      DownloadTaskState.stalledUP => '做种中',
      DownloadTaskState.pausedDL ||
      DownloadTaskState.pausedUP ||
      DownloadTaskState.stoppedDL => '已暂停',
      DownloadTaskState.error => '错误',
      DownloadTaskState.missingFiles => '文件丢失',
      DownloadTaskState.queuedDL || DownloadTaskState.queuedUP => '排队中',
      DownloadTaskState.checkingDL ||
      DownloadTaskState.checkingUP ||
      DownloadTaskState.checkingResumeData => '校验中',
      DownloadTaskState.allocating => '分配中',
      DownloadTaskState.moving => '移动中',
      _ => DownloadTaskState.isDownloading(task.state) ? '下载中' : '未知',
    };
    final color = switch (label) {
      '做种中' => Color(dark ? 0xff85e991 : 0xff238335),
      '下载中' => Color(dark ? 0xffffa451 : 0xffbb5000),
      '错误' || '文件丢失' => Theme.of(context).colorScheme.error,
      _ => Theme.of(context).colorScheme.onSurfaceVariant,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: color.withValues(alpha: .14),
      ),
      child: Text(
        label,
        style: _numbers.copyWith(color: color, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _progress(BuildContext context, DownloadTask task) {
    final percent = (task.progress * 100)
        .toStringAsFixed(1)
        .replaceFirst(RegExp(r'\.0$'), '');
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 10,
              color: Colors.grey.withValues(alpha: .2),
              alignment: Alignment.centerLeft,
              child: AnimatedFractionallySizedBox(
                duration: PigeonMotion.duration(context, PigeonMotion.enter),
                curve: PigeonMotion.easeOut,
                widthFactor: task.progress.clamp(0, 1),
                child: Container(
                  decoration: const ShapeDecoration(
                    shape: StadiumBorder(),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xffffbb50), Color(0xffff861a)],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 48,
          child: Text('$percent%', textAlign: TextAlign.end, style: _numbers),
        ),
      ],
    );
  }

  Widget _actions(BuildContext context, DownloadTask task) {
    final resume =
        DownloadTaskState.isPaused(task.state) ||
        const {
          DownloadTaskState.queuedUP,
          DownloadTaskState.error,
          DownloadTaskState.stoppedDL,
          DownloadTaskState.missingFiles,
        }.contains(task.state);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: resume ? '恢复' : '暂停',
          onPressed: () => (resume ? onResume : onPause)(task.hash),
          icon: CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xffffe5b0),
            foregroundColor: const Color(0xffbb5000),
            child: PigeonAnimatedIcon(
              resume ? Icons.play_arrow_rounded : Icons.pause_rounded,
            ),
          ),
        ),
        PopupMenuButton<String>(
          popUpAnimationStyle: PigeonMotion.menu(context),
          tooltip: '更多操作',
          icon: const Icon(Icons.more_horiz_rounded),
          onSelected: (value) {
            if (value == 'delete') {
              onDelete(task);
              return;
            }
            showPigeonDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(task.name),
                scrollable: true,
                content: Text(
                  [
                    if (task.category.isNotEmpty) '分类  ${task.category}',
                    if (task.tags.isNotEmpty) '标签  ${task.tags.join('、')}',
                    '已上传  ${FormatUtil.formatFileSize(task.uploaded)}',
                    '分享率  ${task.ratio.toStringAsFixed(2)}',
                    if (task.eta > 0 && task.eta < kInfinityEtaInSeconds)
                      '剩余时间  ${FormatUtil.formatEta(task.eta)}',
                  ].join('\n'),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            );
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'details', child: Text('任务详情')),
            PopupMenuItem(value: 'delete', child: Text('删除任务')),
          ],
        ),
      ],
    );
  }
}
