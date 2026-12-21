import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../widgets/pigeon_notice.dart';
import 'screen_utils.dart';

class NotificationHelper {
  static const Duration _showAnimationDuration = Duration(milliseconds: 220);
  static const Duration _hideAnimationDuration = Duration(milliseconds: 180);
  // 64 logical pixels at 160 dpi is roughly one centimetre.
  static const double _mobileLift = 64;
  static const double _maxWidth = 520;

  static OverlayEntry? _currentEntry;
  static _NotificationHandle? _currentHandle;
  static Timer? _autoDismissTimer;
  static int _notificationVersion = 0;

  static void showInfo(
    BuildContext context,
    String message, {
    Duration? duration,
  }) => _show(context, message, NoticeKind.info, duration: duration);

  static void showSuccess(
    BuildContext context,
    String message, {
    Duration? duration,
  }) => _show(context, message, NoticeKind.success, duration: duration);

  static void showWarning(
    BuildContext context,
    String message, {
    String? detail,
    NoticeAction? action,
    Duration? duration,
  }) => _show(
    context,
    message,
    NoticeKind.warning,
    detail: detail,
    action: action,
    duration: duration,
  );

  static void showError(
    BuildContext context,
    String message, {
    String? detail,
    NoticeAction? action,
    Duration? duration,
  }) {
    // Existing call sites often pass a single "operation failed: reason" string.
    final separator = detail == null
        ? RegExp(r'失败[:：]').firstMatch(message)
        : null;
    if (separator != null) {
      detail = message.substring(separator.end).trim();
      message = message.substring(0, separator.end - 1);
    }
    _show(
      context,
      message,
      NoticeKind.error,
      detail: detail,
      action: action,
      duration: duration,
    );
  }

  static void _show(
    BuildContext context,
    String message,
    NoticeKind kind, {
    String? detail,
    NoticeAction? action,
    Duration? duration,
  }) {
    if (!context.mounted) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || !overlay.mounted) return;

    final version = ++_notificationVersion;
    _removeCurrent(immediately: true);

    final handle = _NotificationHandle();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) {
        return _NotificationOverlay(
          handle: handle,
          message: message,
          kind: kind,
          detail: detail,
          action: action == null
              ? null
              : (
                  label: action.label,
                  onPressed: () {
                    if (context.mounted) action.onPressed();
                  },
                ),
          onHidden: () {
            if (!identical(_currentEntry, entry)) {
              _removeEntry(entry);
              return;
            }

            _autoDismissTimer?.cancel();
            _autoDismissTimer = null;
            _currentHandle = null;
            _currentEntry = null;
            _removeEntry(entry);
          },
        );
      },
    );

    _currentEntry = entry;
    _currentHandle = handle;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_notificationVersion != version) return;
      if (!overlay.mounted) {
        _clearIfCurrent(entry);
        return;
      }

      try {
        overlay.insert(entry);
      } catch (_) {
        _clearIfCurrent(entry);
        return;
      }

      if (_notificationVersion != version) {
        _removeEntry(entry);
        return;
      }

      _autoDismissTimer?.cancel();
      final timeout =
          duration ??
          Duration(
            seconds: action != null
                ? 8
                : kind == NoticeKind.error || kind == NoticeKind.warning
                ? 4
                : 3,
          );
      _autoDismissTimer = Timer(timeout, () {
        if (_notificationVersion != version) return;
        _dismissCurrent();
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  static void _dismissCurrent() {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;

    final entry = _currentEntry;
    final handle = _currentHandle;
    if (entry != null && (handle == null || !handle.isAttached)) {
      _currentEntry = null;
      _currentHandle = null;
      _removeEntry(entry);
      return;
    }

    handle?.dismiss();
  }

  static void _removeCurrent({required bool immediately}) {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;

    final entry = _currentEntry;
    final handle = _currentHandle;
    _currentEntry = null;
    _currentHandle = null;

    if (entry == null) return;

    if (immediately) {
      handle?.detach();
      _removeEntry(entry);
      return;
    }

    handle?.dismiss();
  }

  static void _removeEntry(OverlayEntry entry) {
    try {
      entry.remove();
    } catch (_) {
      // OverlayEntry might not have been inserted yet.
    }
  }

  static void _clearIfCurrent(OverlayEntry entry) {
    if (!identical(_currentEntry, entry)) return;
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    _currentHandle = null;
    _currentEntry = null;
  }

  @visibleForTesting
  static void resetForTest() {
    _notificationVersion++;
    _removeCurrent(immediately: true);
  }
}

class _NotificationHandle {
  Future<void> Function()? _dismiss;

  void attach(Future<void> Function() dismiss) {
    _dismiss = dismiss;
  }

  void detach() {
    _dismiss = null;
  }

  bool get isAttached => _dismiss != null;

  void dismiss() {
    _dismiss?.call();
  }
}

class _NotificationOverlay extends StatefulWidget {
  const _NotificationOverlay({
    required this.handle,
    required this.message,
    required this.kind,
    required this.detail,
    required this.action,
    required this.onHidden,
  });

  final _NotificationHandle handle;
  final String message;
  final NoticeKind kind;
  final String? detail;
  final NoticeAction? action;
  final VoidCallback onHidden;

  @override
  State<_NotificationOverlay> createState() => _NotificationOverlayState();
}

class _NotificationOverlayState extends State<_NotificationOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  bool _isDismissing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: NotificationHelper._showAnimationDuration,
      reverseDuration: NotificationHelper._hideAnimationDuration,
    );
    _opacity = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _slide = Tween<Offset>(begin: const Offset(0, -0.12), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _controller,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          ),
        );

    widget.handle.attach(_dismiss);
    _controller.forward();
  }

  @override
  void didUpdateWidget(covariant _NotificationOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.handle, widget.handle)) {
      oldWidget.handle.detach();
      widget.handle.attach(_dismiss);
    }
  }

  Future<void> _dismiss() async {
    if (_isDismissing) return;
    _isDismissing = true;
    widget.handle.detach();

    if (_controller.status != AnimationStatus.dismissed) {
      try {
        await _controller.reverse();
      } on TickerCanceled {
        return;
      }
    }

    if (!mounted) return;
    widget.onHidden();
  }

  @override
  void dispose() {
    widget.handle.detach();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final desktop = ScreenUtils.isLargeScreen(context);
    final bottom =
        !desktop &&
        (widget.kind == NoticeKind.info || widget.kind == NoticeKind.success);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final action = widget.action;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          keyboard + (bottom ? NotificationHelper._mobileLift : 0),
        ),
        child: Align(
          alignment: bottom ? Alignment.bottomCenter : Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NotificationHelper._maxWidth,
            ),
            child: FadeTransition(
              opacity: _opacity,
              child: SlideTransition(
                position: _slide,
                child: SingleChildScrollView(
                  primary: false,
                  clipBehavior: Clip.none,
                  child: PigeonNotice(
                    kind: widget.kind,
                    message: widget.message,
                    detail: widget.detail,
                    onDismiss: _dismiss,
                    action: action == null
                        ? null
                        : (
                            label: action.label,
                            onPressed: () {
                              if (_isDismissing) return;
                              unawaited(_dismiss());
                              action.onPressed();
                            },
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
