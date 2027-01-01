import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/theme/pigeon_motion.dart';
import '../widgets/pigeon_notice.dart';
import 'screen_utils.dart';

class NotificationHelper {
  // 64 logical pixels at 160 dpi is roughly one centimetre.
  static const double _mobileLift = 64;
  static const double _maxWidth = 520;

  static _NotificationHandle? _current;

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

    var handle = _current;
    if (handle == null || handle.overlay != overlay) {
      handle?.remove();
      _current = handle = _NotificationHandle(overlay);
    }
    final current = handle;
    current.timer?.cancel();
    current.child = _NotificationOverlay(
      handle: current,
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
        if (_current != current) return;
        _current = null;
        current.remove();
      },
    );

    final timeout =
        duration ??
        Duration(
          seconds: action != null
              ? 8
              : kind == NoticeKind.error || kind == NoticeKind.warning
              ? 4
              : 3,
        );
    void startTimer() {
      current.timer = Timer(timeout, () {
        final dismiss = current.dismiss;
        if (dismiss == null) {
          current.child.onHidden();
        } else {
          dismiss();
        }
      });
    }

    // 在同一浮层中更新内容，保留正在播放的动画。
    if (current.inserted) {
      current.entry.markNeedsBuild();
      startTimer();
      return;
    }
    final child = current.child;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current != current || current.child != child) return;
      if (!overlay.mounted) {
        child.onHidden();
        return;
      }
      overlay.insert(current.entry);
      current.inserted = true;
      startTimer();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @visibleForTesting
  static void resetForTest() {
    _current?.remove();
    _current = null;
  }
}

class _NotificationHandle {
  _NotificationHandle(this.overlay);

  final OverlayState overlay;
  late final entry = OverlayEntry(builder: (_) => child);
  late _NotificationOverlay child;
  bool inserted = false;
  Timer? timer;
  VoidCallback? dismiss;

  void remove() {
    timer?.cancel();
    if (inserted) entry.remove();
    entry.dispose();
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
  bool _isDismissing = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: PigeonMotion.enter,
      reverseDuration: PigeonMotion.exit,
    );
    widget.handle.dismiss = _dismiss;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (PigeonMotion.reduced(context)) {
      _controller.value = _isDismissing ? 0 : 1;
      if (_isDismissing) _finishDismiss();
    } else if (!_started) {
      _controller.animateTo(1, curve: PigeonMotion.easeOut);
    }
    _started = true;
  }

  @override
  void didUpdateWidget(covariant _NotificationOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isDismissing) {
      _isDismissing = false;
      if (PigeonMotion.reduced(context)) {
        _controller.value = 1;
      } else {
        _controller.animateTo(1, curve: PigeonMotion.easeOut);
      }
    }
  }

  bool get _current => mounted && widget.handle.child == widget;

  void _finishDismiss() {
    if (_current && _isDismissing) widget.onHidden();
  }

  void _dismiss() {
    if (!_current || _isDismissing) return;
    widget.handle.timer?.cancel();
    setState(() => _isDismissing = true);
    if (PigeonMotion.reduced(context)) {
      _finishDismiss();
      return;
    }
    _controller
        .animateBack(0, curve: PigeonMotion.easeIn)
        .then((_) => _finishDismiss());
  }

  @override
  void dispose() {
    widget.handle.dismiss = null;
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
    final notice = widget;
    final action = notice.action;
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
              opacity: _controller,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: Offset(0, bottom ? 0.24 : -0.24),
                  end: Offset.zero,
                ).animate(_controller),
                child: SingleChildScrollView(
                  primary: false,
                  clipBehavior: Clip.none,
                  child: IgnorePointer(
                    ignoring: _isDismissing,
                    child: PigeonNotice(
                      key: ObjectKey(notice),
                      kind: widget.kind,
                      message: widget.message,
                      detail: widget.detail,
                      onDismiss: () {
                        if (widget == notice) _dismiss();
                      },
                      action: action == null
                          ? null
                          : (
                              label: action.label,
                              onPressed: () {
                                if (!_current ||
                                    widget != notice ||
                                    _isDismissing) {
                                  return;
                                }
                                _dismiss();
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
      ),
    );
  }
}
