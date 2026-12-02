import 'package:material_ui/material_ui.dart';

import '../pages/download_tasks_page.dart';
import '../pages/server_settings_page.dart';
import '../pages/settings_page.dart';
import '../pages/about_page.dart';
import '../app.dart';

class AppDrawer extends StatelessWidget {
  static const double _itemVerticalMargin = 2;
  static const double fixedSidebarFirstItemTop = 18;

  final VoidCallback? onSettingsChanged;
  final String? currentRoute;
  final bool isFixedSidebar;

  const AppDrawer({
    super.key,
    this.onSettingsChanged,
    this.currentRoute,
    this.isFixedSidebar = false,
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final start = colors.brightness == Brightness.dark
        ? Color.lerp(colors.primaryContainer, colors.primary, 0.24)!
        : Color.lerp(colors.primary, colors.onPrimary, 0.07)!;
    final end = Color.lerp(start, Colors.black, 0.25)!;
    final facet = Color.lerp(end, Colors.black, 0.5)!.withValues(alpha: 0.30);

    return SizedBox(
      // 对齐常规手机宽度下关于页的品牌卡片，已包含状态栏区域。
      height: 160,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [start, end]),
        ),
        child: CustomPaint(
          painter: _DrawerHeaderFacet(facet),
          child: SafeArea(
            bottom: false,
            minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: AlignmentDirectional.bottomStart,
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        'PT',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          color: end,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      'PT Mate',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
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
}

class _DrawerHeaderFacet extends CustomPainter {
  const _DrawerHeaderFacet(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final facet = Path()
      ..moveTo(size.width * 0.93, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * 0.46, size.height)
      ..close();
    canvas.drawPath(facet, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DrawerHeaderFacet oldDelegate) =>
      color != oldDelegate.color;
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
        color: isActive ? colorScheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          selected: isActive,
          selectedColor: colorScheme.onPrimaryContainer,
          iconColor: colorScheme.onSurfaceVariant,
          textColor: colorScheme.onSurface,
          leading: Icon(
            icon,
            color: isActive ? colorScheme.onPrimaryContainer : null,
          ),
          title: Text(
            title,
            style: TextStyle(
              fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
              color: isActive ? colorScheme.onPrimaryContainer : null,
            ),
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}
