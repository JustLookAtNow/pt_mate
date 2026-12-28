import 'package:material_ui/material_ui.dart';

enum NoticeKind {
  error(Color(0xffed4641), Icons.priority_high_rounded),
  warning(Color(0xffffb416), Icons.warning_rounded),
  success(Color(0xff39ae42), Icons.check_rounded),
  info(Color(0xff2689e9), Icons.info_rounded);

  const NoticeKind(this.color, this.icon);
  final Color color;
  final IconData icon;
}

typedef NoticeAction = ({String label, VoidCallback onPressed});

/// Shared surface for in-page failures and transient notifications.
class PigeonNotice extends StatelessWidget {
  const PigeonNotice({
    super.key,
    required this.kind,
    required this.message,
    this.onDismiss,
    this.detail,
    this.action,
  });

  final NoticeKind kind;
  final String message;
  final String? detail;
  final NoticeAction? action;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final paper = colors.surfaceContainerLow;
    final accent = kind.color;
    final description = detail?.trim();
    final hasDetail = description != null && description.isNotEmpty;
    final actionButton = action == null
        ? null
        : TextButton(
            onPressed: action!.onPressed,
            style: TextButton.styleFrom(
              foregroundColor: dark
                  ? const Color(0xfffff8ee)
                  : Color.lerp(accent, Colors.black, .54),
              backgroundColor: Color.lerp(paper, accent, dark ? .36 : .19),
              visualDensity: VisualDensity.standard,
              tapTargetSize: MaterialTapTargetSize.padded,
              minimumSize: const Size(64, 34),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(action!.label),
          );
    Widget content(bool stackAction) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 5, 1, 5),
        child: Row(
          children: [
            _NoticeBadge(kind),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message,
                      key: const Key('notification_helper_message'),
                      maxLines: hasDetail ? 2 : 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (hasDetail) ...[
                      const SizedBox(height: 2),
                      Text(
                        description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ],
                    if (stackAction && actionButton != null) actionButton,
                  ],
                ),
              ),
            ),
            if (!stackAction && actionButton != null) ...[
              const SizedBox(width: 6),
              actionButton,
            ],
            if (onDismiss != null)
              IconButton(
                tooltip: '关闭',
                visualDensity: VisualDensity.standard,
                onPressed: onDismiss,
                color: colors.onSurfaceVariant,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
          ],
        ),
      );
    }

    return Semantics(
      liveRegion: true,
      onDismiss: onDismiss,
      child: GestureDetector(
        onPanEnd: onDismiss == null
            ? null
            : (event) {
                if (event.velocity.pixelsPerSecond.distance >= 260) {
                  onDismiss?.call();
                }
              },
        child: Material(
          key: const Key('notification_helper_toast'),
          color: paper,
          elevation: dark ? 0 : 5,
          shadowColor: theme.cardTheme.shadowColor ?? Colors.black26,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: dark ? const Color(0xff6575be) : Colors.white70,
            ),
          ),
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color.lerp(paper, accent, dark ? .14 : .13)!, paper],
                end: const Alignment(-.30, 0),
              ),
            ),
            child: actionButton == null
                ? content(false)
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final minWidth =
                          300 * MediaQuery.textScalerOf(context).scale(14) / 14;
                      return content(constraints.maxWidth < minWidth);
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

class _NoticeBadge extends StatelessWidget {
  const _NoticeBadge(this.kind);
  final NoticeKind kind;

  @override
  Widget build(BuildContext context) {
    final color = kind.color;
    if (kind == NoticeKind.warning) {
      return Icon(
        kind.icon,
        size: 34,
        color: color,
        shadows: [
          Shadow(
            color: color.withValues(alpha: .32),
            offset: const Offset(0, 2),
            blurRadius: 4,
          ),
        ],
      );
    }
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-.48, -.62),
          radius: .93,
          colors: [
            Color.lerp(color, Colors.white, .6)!,
            color,
            Color.lerp(color, Colors.black, .2)!,
          ],
          stops: const [0, .65, 1],
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: .29),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Center(
        child: kind == NoticeKind.info
            ? const Text(
                'i',
                semanticsLabel: '',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 24,
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                ),
              )
            : Icon(kind.icon, color: Colors.white, size: 24),
      ),
    );
  }
}
