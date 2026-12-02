import 'package:material_ui/material_ui.dart';

import 'app_drawer.dart';
import '../utils/screen_utils.dart';

class ResponsiveLayout extends StatelessWidget {
  final Widget body;
  final PreferredSizeWidget? appBar;
  final PreferredSizeWidget? desktopAppBar;
  final String? currentRoute;
  final VoidCallback? onSettingsChanged;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;

  const ResponsiveLayout({
    super.key,
    required this.body,
    this.appBar,
    this.desktopAppBar,
    this.currentRoute,
    this.onSettingsChanged,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 判断是否为大屏设备（宽度大于 768px）
        final isLargeScreen = ScreenUtils.isLargeScreen(context);

        if (isLargeScreen) {
          // 大屏设备：使用固定侧边栏布局
          return Scaffold(
            appBar: desktopAppBar ?? _buildAppBarForLargeScreen(),
            floatingActionButton: floatingActionButton,
            floatingActionButtonLocation: floatingActionButtonLocation,
            body: SafeArea(
              top: true,
              bottom: true,
              child: Row(
                children: [
                  // 固定侧边栏
                  SizedBox(
                    width: 240,
                    child: AppDrawer(
                      currentRoute: currentRoute,
                      onSettingsChanged: onSettingsChanged,
                      isFixedSidebar: true,
                    ),
                  ),
                  // 主内容区域
                  Expanded(child: body),
                ],
              ),
            ),
          );
        } else {
          // 小屏设备：使用传统的 Drawer 布局
          return Scaffold(
            appBar: appBar,
            drawer: AppDrawer(
              currentRoute: currentRoute,
              onSettingsChanged: onSettingsChanged,
              isFixedSidebar: false,
            ),
            floatingActionButton: floatingActionButton,
            floatingActionButtonLocation: floatingActionButtonLocation,
            body: SafeArea(top: true, bottom: true, child: body),
          );
        }
      },
    );
  }

  PreferredSizeWidget? _buildAppBarForLargeScreen() {
    final bar = appBar;
    if (bar is! AppBar) return bar;
    return AppBar(
      title: bar.title,
      actions: bar.actions,
      flexibleSpace: bar.flexibleSpace,
      bottom: bar.bottom,
      backgroundColor: bar.backgroundColor,
      foregroundColor: bar.foregroundColor,
      surfaceTintColor: bar.surfaceTintColor,
      scrolledUnderElevation: bar.scrolledUnderElevation,
      iconTheme: bar.iconTheme,
      actionsIconTheme: bar.actionsIconTheme,
      titleTextStyle: bar.titleTextStyle,
      systemOverlayStyle: bar.systemOverlayStyle,
      toolbarHeight: bar.toolbarHeight,
      titleSpacing: bar.titleSpacing,
      // 大屏设备不需要菜单按钮，因为侧边栏是固定显示的。
      automaticallyImplyLeading: false,
    );
  }
}
