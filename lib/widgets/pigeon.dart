import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/theme/app_tokens.dart';
import '../services/theme/pigeon_motion.dart';
import '../services/theme/theme_manager.dart';
import '../utils/screen_utils.dart';

/// 关于页使用全景，页头按比例裁切云层。
class PigeonSky extends StatelessWidget {
  const PigeonSky({super.key, this.header = false, this.preview});
  final PigeonTheme? preview;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final night = preview == null
        ? theme.brightness == Brightness.dark
        : preview == PigeonTheme.moon;
    final blue = preview == null
        ? theme.extension<PigeonPalette>()?.blue == true
        : preview == PigeonTheme.blue;
    Widget clouds = Image.asset(
      night ? 'assets/pigeon/night.webp' : 'assets/pigeon/dawn.webp',
      fit: BoxFit.cover,
      alignment: header
          ? Alignment(0, night ? -.79 : .44)
          : preview != null && night
          ? Alignment.centerRight
          : Alignment.center,
      excludeFromSemantics: true,
    );
    if (!night && blue) {
      // Map the warm sky to blue while keeping the clouds white.
      clouds = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          0,
          0,
          1,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        child: clouds,
      );
    }
    if (!header) return clouds;
    return Stack(
      fit: StackFit.expand,
      children: [
        clouds,
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.64, 1],
              colors: [
                theme.scaffoldBackgroundColor.withValues(alpha: 0),
                theme.scaffoldBackgroundColor,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class PigeonHeader extends StatelessWidget implements PreferredSizeWidget {
  const PigeonHeader({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    this.onTitleTap,
    this.titleKey,
    this.subtitle,
    this.toolbar,
    this.inline = false,
  });

  final String title;
  final Widget? leading;
  final List<Widget> actions;
  final VoidCallback? onTitleTap;
  final Key? titleKey;
  final Widget? subtitle;
  final Widget? toolbar;
  final bool inline;

  @override
  Size get preferredSize =>
      Size.fromHeight(82 + (toolbar != null && !inline ? 58 : 0));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = ScreenUtils.isLargeScreen(context);
    final ink = theme.colorScheme.onSurface;
    final label = Text(
      title,
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
      style: TextStyle(
        color: ink,
        fontSize: desktop ? 24 : 19,
        fontWeight: FontWeight.w800,
      ),
    );
    final brand = LayoutBuilder(
      builder: (context, bounds) {
        final birdSize = bounds.maxWidth < 145
            ? 42.0
            : desktop
            ? 80.0
            : 64.0;
        return Row(
          children: [
            if (bounds.maxWidth > 85) ...[
              Image.asset(
                'assets/pigeon/bird.webp',
                width: birdSize,
                cacheWidth: 240,
                excludeFromSemantics: true,
              ),
              if (bounds.maxWidth >= 145) SizedBox(width: desktop ? 8 : 6),
            ],
            Expanded(
              child: SizedBox.expand(
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    if (bounds.maxWidth > (subtitle == null ? 158 : 480))
                      Positioned(
                        left: subtitle == null ? 0 : 200,
                        bottom: 3,
                        child: Image.asset(
                          'assets/pigeon/trail.webp',
                          width: (bounds.maxWidth - birdSize).clamp(
                            0,
                            desktop ? 188 : 120,
                          ),
                          height: 30,
                          fit: BoxFit.fill,
                          cacheWidth: 520,
                          excludeFromSemantics: true,
                        ),
                      ),
                    if (subtitle != null)
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(child: label),
                          Flexible(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 195),
                              child: subtitle!,
                            ),
                          ),
                        ],
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: onTitleTap == null
                            ? label
                            : TextButton(
                                key: titleKey,
                                onPressed: onTitleTap,
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  foregroundColor: ink,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(child: label),
                                    const Icon(Icons.expand_more, size: 20),
                                  ],
                                ),
                              ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
    return AppBar(
      automaticallyImplyLeading:
          !desktop || ModalRoute.of(context)?.canPop == true,
      leading: leading,
      leadingWidth: 48,
      titleSpacing: desktop ? 16 : 0,
      toolbarHeight: 82,
      centerTitle: false,
      title: SizedBox(
        height: 80,
        child: inline
            ? Row(
                children: [
                  Flexible(flex: 4, child: brand),
                  const SizedBox(width: 12),
                  Expanded(flex: 6, child: toolbar!),
                ],
              )
            : brand,
      ),
      actions: actions,
      foregroundColor: ink,
      iconTheme: IconThemeData(color: ink),
      actionsIconTheme: IconThemeData(color: ink),
      scrolledUnderElevation: 0,
      elevation: 0,
      backgroundColor: theme.scaffoldBackgroundColor,
      systemOverlayStyle: theme.brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      flexibleSpace: const PigeonSky(header: true),
      bottom: toolbar != null && !inline
          ? PreferredSize(
              preferredSize: const Size.fromHeight(58),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: toolbar,
              ),
            )
          : null,
    );
  }
}

/// 金色勾选标记与连接状态独立显示。
class PigeonCheck extends StatelessWidget {
  const PigeonCheck({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: PigeonMotion.duration(context, PigeonMotion.release),
    curve: PigeonMotion.spring,
    tween: Tween(begin: .64, end: 1),
    builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
    child: Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: PigeonPalette.gold,
      ),
      child: Icon(
        Icons.check_rounded,
        size: size * .82,
        color: PigeonPalette.ink,
      ),
    ),
  );
}
