import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pt_mate/utils/notification_helper.dart';

import '../services/app_update_flow_controller.dart';
import '../services/update_service.dart';
import '../utils/url_launcher_helper.dart';
import '../utils/screen_utils.dart';
import '../widgets/pigeon.dart';
import '../widgets/update_notification_dialog.dart';

const _githubMark = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path d="M12 0a12 12 0 0 0-3.8 23.4c.6.1.8-.3.8-.6v-2.2c-3.3.7-4-1.4-4-1.4-.6-1.4-1.4-1.7-1.4-1.7-1.1-.8.1-.8.1-.8 1.2.1 1.9 1.3 1.9 1.3 1.1 1.9 2.8 1.4 3.5 1.1.1-.8.4-1.3.8-1.6-2.7-.3-5.5-1.3-5.5-6A4.7 4.7 0 0 1 5.7 8.3c-.1-.3-.5-1.6.1-3.3 0 0 1-.3 3.3 1a12 12 0 0 1 6 0c2.3-1.3 3.3-1 3.3-1 .6 1.7.2 3 .1 3.3a4.7 4.7 0 0 1 1.3 3.2c0 4.7-2.8 5.7-5.5 6 .5.4.9 1.1.9 2.2v3.1c0 .3.2.7.8.6A12 12 0 0 0 12 0Z"/>
</svg>
''';
const _repositoryUrl = 'https://github.com/JustLookAtNow/pt_mate';
const _releasesUrl = '$_repositoryUrl/releases';
const _issuesUrl = '$_repositoryUrl/issues';
const _telegramUrl = 'https://t.me/pt_mate';
const _userGuideUrl = '$_repositoryUrl/blob/master/docs/USER_GUIDE.md';
const _siteGuideUrl =
    '$_repositoryUrl/blob/master/docs/SITE_CONFIGURATION_GUIDE.md';
const _licenseUrl = '$_repositoryUrl/blob/master/LICENSE';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
    // 进入关于页时自动检查一次更新（静默，无更新不提示）
    _checkUpdateOnEnter();
  }

  Future<void> _loadPackageInfo() async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (!mounted) return;
    final buildNumber = packageInfo.buildNumber.trim();
    setState(() {
      _version = buildNumber.isEmpty
          ? 'v${packageInfo.version}'
          : 'v${packageInfo.version}+$buildNumber';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AboutContent(
        version: _version.isEmpty ? '读取中...' : _version,
        onCheckUpdate: _onCheckUpdatePressed,
        onOpenUrl: _openUrl,
        onCopyVersion: _copyVersionInfo,
      ),
    );
  }

  Future<void> _openUrl(String url) async {
    await UrlLauncherHelper.launchBrowser(context, url);
  }

  Future<void> _copyVersionInfo() async {
    final version = _version.isEmpty ? '未知版本' : _version;
    await Clipboard.setData(
      ClipboardData(text: 'PT Mate $version\n$_repositoryUrl'),
    );
    if (!mounted) return;
    NotificationHelper.showSuccess(context, '版本信息已复制');
  }

  Future<void> _checkUpdateOnEnter() async {
    try {
      final result = await UpdateService.instance.manualCheckForUpdates();
      if (!mounted || result == null) return;
      final suppressed = await UpdateService.instance
          .isAutoUpdateDialogSuppressed();
      if (!mounted) return;
      if (result.hasUpdate && !suppressed) {
        await UpdateNotificationDialog.show(context, result);
      }
    } catch (e) {
      // 静默失败，不影响用户浏览关于页
    }
  }

  Future<void> _onCheckUpdatePressed() async {
    try {
      final updateFlow = AppUpdateFlowController.instance;
      final activeUpdateResult = updateFlow.currentUpdateResult;
      if (updateFlow.state.isRunning && activeUpdateResult != null) {
        await UpdateNotificationDialog.show(context, activeUpdateResult);
        return;
      }

      final result = await UpdateService.instance.manualCheckForUpdates();
      if (!mounted) return;
      if (result == null) {
        NotificationHelper.showError(context, '检查更新失败，请稍后重试');
        return;
      }
      if (result.hasUpdate) {
        await UpdateNotificationDialog.show(context, result);
      } else {
        NotificationHelper.showInfo(context, '当前已是最新版本');
      }
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '检查更新时发生错误：$e');
    }
  }
}

class AboutContent extends StatelessWidget {
  const AboutContent({
    super.key,
    required this.version,
    required this.onCheckUpdate,
    required this.onOpenUrl,
    required this.onCopyVersion,
  });

  final String version;
  final VoidCallback onCheckUpdate;
  final ValueChanged<String> onOpenUrl;
  final VoidCallback onCopyVersion;

  @override
  Widget build(BuildContext context) {
    final wide = ScreenUtils.isLargeScreen(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? const Color(0xfffff8ee) : const Color(0xff101e46);
    return Stack(
      fit: StackFit.expand,
      children: [
        PigeonSky(),
        SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: BackButton(
                  color: ink,
                  onPressed: () {
                    final navigator = Navigator.of(context);
                    if (navigator.canPop()) {
                      navigator.pop();
                    } else {
                      navigator.pushReplacementNamed('/');
                    }
                  },
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    return _layout(bounds, wide, ink, dark);
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _layout(BoxConstraints bounds, bool wide, Color ink, bool dark) {
    final width = bounds.maxWidth.clamp(0.0, wide ? 1040.0 : 440.0);
    final artWidth = wide ? width * .38 : width * .65;
    final art = SizedBox(
      width: artWidth,
      height: artWidth * .92,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: artWidth * (wide ? .30 : .16),
            top: artWidth * (wide ? .61 : .64),
            width: artWidth * (wide ? 1.04 : .86),
            child: Image.asset(
              'assets/pigeon/trail.webp',
              excludeFromSemantics: true,
            ),
          ),
          Positioned(
            left: 0,
            top: -artWidth * .08,
            width: artWidth * .91,
            child: Image.asset(
              'assets/pigeon/bird.webp',
              excludeFromSemantics: true,
            ),
          ),
        ],
      ),
    );
    final info = SizedBox(
      width: width * (wide ? .47 : .84),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'PT Mate',
              style: TextStyle(
                color: ink,
                fontSize: width * (wide ? .093 : .145),
                height: 1.1,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Text(
            version,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: wide ? 20 : 17,
              color: dark ? const Color(0xffbbc4e2) : const Color(0xff495574),
            ),
          ),
          const SizedBox(height: 24),
          _actions(wide),
        ],
      ),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.only(top: artWidth * .06, bottom: 24),
      child: Center(
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              if (wide)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    art,
                    Padding(
                      padding: EdgeInsets.only(bottom: artWidth * .12),
                      child: info,
                    ),
                  ],
                )
              else ...[
                art,
                info,
                const SizedBox(height: 28),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _details(wide),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _details(bool wide) {
    Widget link(IconData icon, String title, String url) => ListTile(
      leading: Icon(icon, size: 21),
      title: Text(title),
      trailing: const Icon(Icons.north_east, size: 16),
      onTap: () => onOpenUrl(url),
    );

    Widget panel(List<Widget> rows) => Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) const Divider(height: 1, indent: 54, endIndent: 16),
            row,
          ],
        ],
      ),
    );

    final updates = panel([
      const _BetaUpdateTile(),
      link(Icons.history, '版本发布记录', _releasesUrl),
      ListTile(
        leading: const Icon(Icons.copy_outlined, size: 21),
        title: const Text('复制版本信息'),
        onTap: onCopyVersion,
      ),
      link(Icons.balance_outlined, 'MIT License', _licenseUrl),
    ]);
    final help = panel([
      link(Icons.menu_book_outlined, '使用指南', _userGuideUrl),
      link(Icons.tune, '网站配置指南', _siteGuideUrl),
      link(Icons.send_outlined, 'Telegram 群', _telegramUrl),
      link(Icons.feedback_outlined, '反馈问题', _issuesUrl),
    ]);
    return Column(
      children: [
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: updates),
              const SizedBox(width: 16),
              Expanded(child: help),
            ],
          )
        else ...[
          updates,
          const SizedBox(height: 16),
          help,
        ],
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => onOpenUrl(_repositoryUrl),
          child: const Text('PT Mate  ·  JustLookAtNow'),
        ),
      ],
    );
  }

  Widget _actions(bool wide) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final horizontal =
            wide &&
            bounds.maxWidth >= 340 &&
            MediaQuery.textScalerOf(context).scale(16) <= 19;
        final width = horizontal
            ? (bounds.maxWidth - 16) / 2
            : bounds.maxWidth.clamp(0.0, 280.0);
        final size = Size(width, wide ? 64 : 60);
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: 16,
          runSpacing: 16,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: size,
                maximumSize: Size(width, double.infinity),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
              ),
              onPressed: onCheckUpdate,
              icon: const Icon(Icons.sync, size: 26),
              label: const Text(
                '检查更新',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: size,
                maximumSize: Size(width, double.infinity),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
              ),
              onPressed: () => onOpenUrl(_repositoryUrl),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgPicture.string(
                    _githubMark,
                    width: 24,
                    height: 24,
                    colorFilter: ColorFilter.mode(
                      Theme.of(context).colorScheme.onSurface,
                      BlendMode.srcIn,
                    ),
                  ),

                  const SizedBox(width: 6),
                  const Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'GitHub',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const Icon(Icons.north_east, size: 16),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BetaUpdateTile extends StatefulWidget {
  const _BetaUpdateTile();

  @override
  State<_BetaUpdateTile> createState() => _BetaUpdateTileState();
}

class _BetaUpdateTileState extends State<_BetaUpdateTile> {
  bool _enabled = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await UpdateService.instance.isBetaOptInEnabled();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _loading = false;
    });
  }

  Future<void> _set(bool value) async {
    setState(() {
      _enabled = value;
    });
    await UpdateService.instance.setBetaOptIn(value);
  }

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      secondary: const Icon(Icons.science_outlined, size: 21),
      title: const Text('接收 Beta / RC 更新'),
      value: _enabled,
      onChanged: _loading ? null : _set,
    );
  }
}
