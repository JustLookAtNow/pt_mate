import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pt_mate/pages/download_tasks_page.dart';

import '../services/storage/storage_service.dart';
import '../services/downloader/downloader_config.dart';
import '../services/downloader/downloader_service.dart';
import '../services/downloader/downloader_models.dart';
import '../utils/format.dart';
import '../pages/downloader_settings_page.dart';
import '../utils/screen_utils.dart';
import '../services/theme/pigeon_motion.dart';
import 'pigeon_transitions.dart';

// 右上角全局：默认下载器传输信息，每5秒刷新
class QbSpeedIndicator extends StatefulWidget {
  const QbSpeedIndicator({super.key, this.compact = false});

  final bool compact;

  @override
  State<QbSpeedIndicator> createState() => _QbSpeedIndicatorState();
}

class _QbSpeedIndicatorState extends State<QbSpeedIndicator> {
  Timer? _timer;
  TransferInfo? _info;
  ServerState? _serverState;
  ({String message, bool setup})? _issue;

  @override
  void initState() {
    super.initState();
    _fetch();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _fetch());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _showIssue(String message, {bool setup = false}) {
    if (!mounted) return;
    setState(() {
      _issue = (message: message, setup: setup);
      _info = null;
      _serverState = null;
    });
  }

  Future<void> _fetch() async {
    try {
      final defId = await StorageService.instance.loadDefaultDownloaderId();
      if (defId == null) {
        _showIssue('未设置默认下载器', setup: true);
        return;
      }

      final configs = await StorageService.instance.loadDownloaderConfigs();
      if (configs.isEmpty) {
        _showIssue('没有配置任何下载器', setup: true);
        return;
      }

      // 查找默认客户端
      DownloaderConfig? defaultClient;
      for (final configMap in configs) {
        if (configMap['id'] == defId) {
          defaultClient = DownloaderConfig.fromJson(configMap);
          break;
        }
      }

      if (defaultClient == null) {
        _showIssue('未找到默认下载器 ID: $defId，请重新设置默认下载器');
        return;
      }

      final pwd = await StorageService.instance.loadDownloaderPassword(
        defaultClient.id,
      );
      if ((pwd ?? '').isEmpty) {
        _showIssue('未保存密码');
        return;
      }

      // 使用统一的下载器服务API
      // 同时获取传输信息和服务器状态
      final futures = await Future.wait([
        DownloaderService.instance.getTransferInfo(
          config: defaultClient,
          password: pwd ?? '',
        ),
        DownloaderService.instance.getServerState(
          config: defaultClient,
          password: pwd ?? '',
        ),
      ]);

      if (!mounted) return;
      setState(() {
        _info = futures[0] as TransferInfo;
        _serverState = futures[1] as ServerState;
        _issue = null;
      });
    } catch (e) {
      _showIssue('获取失败: $e');
    }
  }

  void _openDownloader() {
    if (!mounted) return;

    // 检查当前是否已经在下载器设置页面
    final currentRoute = ModalRoute.of(context);
    if (currentRoute != null &&
        currentRoute.settings.name == '/downloader_settings') {
      return; // 已经在下载器设置页面，不需要重复打开
    }
    if (currentRoute != null &&
        currentRoute.settings.name == '/download_tasks') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const DownloaderSettingsPage(),
          settings: const RouteSettings(name: '/downloader_settings'),
        ),
      );
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const DownloadTasksPage(),
          settings: const RouteSettings(name: '/download_tasks'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final foregroundColor =
        IconTheme.of(context).color ??
        theme.appBarTheme.foregroundColor ??
        (colorScheme.brightness == Brightness.dark
            ? colorScheme.onPrimaryContainer
            : colorScheme.onPrimary);

    final issue = _issue;
    if (_info == null || _serverState == null) {
      return IconButton(
        onPressed: _openDownloader,
        tooltip: issue?.message ?? '加载中...',
        icon: AnimatedSwitcher(
          duration: PigeonMotion.duration(context, PigeonMotion.release),
          child: issue == null
              ? SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: foregroundColor,
                  ),
                )
              : Icon(
                  issue.setup
                      ? Icons.download_outlined
                      : Icons.error_outline_rounded,
                  key: ValueKey(issue.setup),
                  color: issue.setup ? foregroundColor : colorScheme.error,
                ),
        ),
      );
    }
    final info = _info!;
    final serverState = _serverState!;
    final compact = widget.compact;
    return PigeonFadeIn(
      child: PigeonPress(
        child: InkWell(
          onTap: _openDownloader,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 5 : 8,
              vertical: 4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!compact) ...[
                      Icon(
                        Icons.cloud_download_outlined,
                        size: 16,
                        color: foregroundColor,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      '↑${Formatters.speedFromBytesPerSec(info.upSpeed)}${ScreenUtils.isLargeScreen(context) ? " (${Formatters.dataFromBytes(info.upTotal)})" : ""} ↓${Formatters.speedFromBytesPerSec(info.dlSpeed)}${ScreenUtils.isLargeScreen(context) ? " (${Formatters.dataFromBytes(info.dlTotal)})" : ""}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: foregroundColor,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '剩余空间 ${Formatters.dataFromBytes(serverState.freeSpaceOnDisk)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foregroundColor,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
