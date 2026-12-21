import 'package:material_ui/material_ui.dart';

import 'pigeon.dart';
import '../pages/download_tasks_page.dart';
import '../pages/server_settings_page.dart';
import '../pages/settings_page.dart';
import '../pages/about_page.dart';
import '../app.dart';
import '../services/theme/app_tokens.dart';

class AppDrawer extends StatelessWidget {
  static const double _itemVerticalMargin = 2;
  static const double fixedSidebarFirstItemTop = 18;

  final VoidCallback? onSettingsChanged;
  final String? currentRoute;
  final bool isFixedSidebar;
  final bool subpage;

  const AppDrawer({
    super.key,
    this.onSettingsChanged,
    this.currentRoute,
    this.isFixedSidebar = false,
    this.subpage = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final drawerContent = Material(
      color: colorScheme.surface,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          if (!isFixedSidebar) ...[
            const _MobileDrawerHeader(),
            const Divider(height: 1),
            const SizedBox(height: 8),
          ] else
            const SizedBox(
              height: fixedSidebarFirstItemTop - _itemVerticalMargin,
            ),
          _DrawerItem(
            icon: Icons.home_outlined,
            title: '主页',
            isActive: currentRoute == '/home' || currentRoute == '/',
            onTap: () {
              if (!isFixedSidebar) {
                Navigator.of(context).pop();
              }
              if (subpage && currentRoute == '/') {
                Navigator.maybePop(context);
                return;
              }
              // 如果不在主页，导航到主页
              if (currentRoute != '/home' && currentRoute != '/') {
                if (isFixedSidebar) {
                  Navigator.of(context).pushReplacement(
                    PageRouteBuilder(
                      pageBuilder: (context, animation1, animation2) =>
                          const HomePage(),
                      settings: const RouteSettings(name: '/'),
                      transitionDuration: Duration.zero,
                      reverseTransitionDuration: Duration.zero,
                    ),
                  );
                } else {
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(
                      builder: (_) => const HomePage(),
                      settings: const RouteSettings(name: '/'),
                    ),
                    (route) => false,
                  );
                }
              }
            },
          ),
          _DrawerItem(
            icon: Icons.download_outlined,
            title: '下载管理',
            isActive: currentRoute == '/download_tasks',
            onTap: () {
              if (!isFixedSidebar) {
                Navigator.of(context).pop();
              }
              if (currentRoute != '/download_tasks') {
                if (isFixedSidebar) {
                  Navigator.of(context).pushReplacement(
                    PageRouteBuilder(
                      pageBuilder: (context, animation1, animation2) =>
                          const DownloadTasksPage(),
                      settings: const RouteSettings(name: '/download_tasks'),
                      transitionDuration: Duration.zero,
                      reverseTransitionDuration: Duration.zero,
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
            },
          ),
          _DrawerItem(
            icon: Icons.dns,
            title: '站点配置',
            isActive: currentRoute == '/server_settings',
            onTap: () {
              if (!isFixedSidebar) {
                Navigator.of(context).pop();
              }
              if (subpage && currentRoute == '/server_settings') {
                Navigator.maybePop(context);
                return;
              }
              if (currentRoute != '/server_settings') {
                if (isFixedSidebar) {
                  Navigator.of(context).pushReplacement(
                    PageRouteBuilder(
                      pageBuilder: (context, animation1, animation2) =>
                          const ServerSettingsPage(),
                      settings: const RouteSettings(name: '/server_settings'),
                      transitionDuration: Duration.zero,
                      reverseTransitionDuration: Duration.zero,
                    ),
                  );
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ServerSettingsPage(),
                      settings: const RouteSettings(name: '/server_settings'),
                    ),
                  );
                }
              }
            },
          ),
          _DrawerItem(
            icon: Icons.settings_outlined,
            title: '设置',
            isActive: currentRoute == '/settings',
            onTap: () async {
              if (!isFixedSidebar) {
                Navigator.of(context).pop();
              }
              if (currentRoute != '/settings') {
                if (isFixedSidebar) {
                  await Navigator.of(context).pushReplacement(
                    PageRouteBuilder(
                      pageBuilder: (context, animation1, animation2) =>
                          const SettingsPage(),
                      settings: const RouteSettings(name: '/settings'),
                      transitionDuration: Duration.zero,
                      reverseTransitionDuration: Duration.zero,
                    ),
                  );
                } else {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const SettingsPage(),
                      settings: const RouteSettings(name: '/settings'),
                    ),
                  );
                  // 从设置页面返回后，重新加载分类配置
                  onSettingsChanged?.call();
                }
              }
            },
          ),
          _DrawerItem(
            icon: Icons.info_outline,
            title: '关于',
            isActive: currentRoute == '/about',
            onTap: () {
              if (!isFixedSidebar) {
                Navigator.of(context).pop();
              }
              if (currentRoute != '/about') {
                if (isFixedSidebar) {
                  Navigator.of(context).pushReplacement(
                    PageRouteBuilder(
                      pageBuilder: (context, animation1, animation2) =>
                          const AboutPage(),
                      settings: const RouteSettings(name: '/about'),
                      transitionDuration: Duration.zero,
                      reverseTransitionDuration: Duration.zero,
                    ),
                  );
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const AboutPage(),
                      settings: const RouteSettings(name: '/about'),
                    ),
                  );
                }
              }
            },
          ),
        ],
      ),
    );

    // 根据 isFixedSidebar 参数决定返回 Drawer 还是直接返回内容
    if (isFixedSidebar) {
      return drawerContent;
    } else {
      return Drawer(child: drawerContent);
    }
  }
}

class _MobileDrawerHeader extends StatelessWidget {
  const _MobileDrawerHeader();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 160,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const PigeonSky(header: true),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Image.asset(
                    'assets/pigeon/bird.webp',
                    width: 84,
                    cacheWidth: 240,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PT Mate',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Image.asset(
                          'assets/pigeon/trail.webp',
                          width: 136,
                          height: 32,
                          fit: BoxFit.fill,
                          excludeFromSemantics: true,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawerItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool isActive;
  final VoidCallback onTap;

  const _DrawerItem({
    required this.icon,
    required this.title,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: AppDrawer._itemVerticalMargin,
      ),
      child: Material(
        color: isActive ? PigeonPalette.gold : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          selected: isActive,
          selectedColor: PigeonPalette.ink,
          iconColor: colorScheme.onSurfaceVariant,
          textColor: colorScheme.onSurface,
          leading: Icon(icon, color: isActive ? PigeonPalette.ink : null),
          title: Text(
            title,
            style: TextStyle(
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              color: isActive ? PigeonPalette.ink : null,
            ),
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}
