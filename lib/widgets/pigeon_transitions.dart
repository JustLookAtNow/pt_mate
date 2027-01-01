import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:material_ui/material_ui.dart';

import '../services/theme/pigeon_motion.dart';

Future<T?> showPigeonDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
}) => Navigator.of(context, rootNavigator: true).push(
  PigeonDialogRoute<T>(
    context: context,
    builder: builder,
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor,
  ),
);

/// 保留 Material 的焦点循环、安全区、遮罩和返回结果，进退共用同一条轨迹。
class PigeonDialogRoute<T> extends DialogRoute<T> {
  PigeonDialogRoute({
    required super.context,
    required super.builder,
    super.barrierDismissible = true,
    Color? barrierColor,
  }) : _reduced = PigeonMotion.reduced(context),
       super(
         traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
         barrierColor:
             barrierColor ??
             DialogTheme.of(context).barrierColor ??
             Colors.black54,
         themes: InheritedTheme.capture(
           from: context,
           to: Navigator.of(context, rootNavigator: true).context,
         ),
       );

  final bool _reduced;

  @override
  Duration get transitionDuration =>
      _reduced ? Duration.zero : PigeonMotion.enter;

  @override
  Duration get reverseTransitionDuration =>
      _reduced ? Duration.zero : PigeonMotion.exit;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (_reduced) return child;
    final progress = animation.drive(CurveTween(curve: PigeonMotion.easeOut));
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: Curves.easeInOut)),
      child: SlideTransition(
        position: progress.drive(
          Tween(begin: const Offset(0, .015), end: Offset.zero),
        ),
        child: ScaleTransition(
          scale: progress.drive(Tween(begin: .965, end: 1)),
          child: child,
        ),
      ),
    );
  }
}

/// 只在内容首次挂载时淡入，滚动或刷新同一份列表不重播。
class PigeonFadeIn extends StatelessWidget {
  const PigeonFadeIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: .35, end: 1),
    duration: PigeonMotion.duration(context, PigeonMotion.release),
    curve: PigeonMotion.easeOut,
    builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
    child: child,
  );
}

/// 留住正在收起的内容，直到高度归零。重复展开时直接从当前帧继续。
class PigeonReveal extends StatefulWidget {
  const PigeonReveal({
    super.key,
    required this.child,
    this.axis = Axis.vertical,
    this.scrollIntoView = false,
  });
  const PigeonReveal.floating({super.key, required this.child})
    : axis = null,
      scrollIntoView = false;

  final Widget? child;
  final Axis? axis;
  final bool scrollIntoView;

  @override
  State<PigeonReveal> createState() => _PigeonRevealState();
}

class _PigeonRevealState extends State<PigeonReveal> {
  Widget? _leaving;

  @override
  void didUpdateWidget(PigeonReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _leaving = widget.child == null && !PigeonMotion.reduced(context)
        ? oldWidget.child ?? _leaving
        : null;
  }

  void _onEnd() {
    if (_leaving != null) setState(() => _leaving = null);
    if (widget.scrollIntoView && widget.child != null) {
      // 展开后的完整高度参与布局后再滚动，键盘上方才放得下整张提示卡。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.child == null) return;
        Scrollable.ensureVisible(
          context,
          alignment: 1,
          duration: PigeonMotion.duration(context, PigeonMotion.enter),
          curve: PigeonMotion.easeOut,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.child != null;
    final vertical = widget.axis == Axis.vertical;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: visible ? 1 : 0),
      duration: PigeonMotion.duration(
        context,
        visible ? PigeonMotion.enter : PigeonMotion.exit,
      ),
      curve: Curves.easeInOut,
      onEnd: _onEnd,
      builder: (context, progress, child) => widget.axis == null
          ? Transform.translate(
              offset: Offset(0, 12 * (1 - progress)),
              child: Opacity(opacity: progress, child: child),
            )
          : ClipRect(
              clipBehavior: progress == 1 ? Clip.none : Clip.hardEdge,
              child: Align(
                alignment: AlignmentDirectional.topStart,
                heightFactor: vertical ? progress : 1,
                widthFactor: vertical ? 1 : progress,
                child: Opacity(opacity: progress, child: child),
              ),
            ),
      child: ExcludeFocus(
        excluding: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: IgnorePointer(
            ignoring: !visible,
            child: widget.child ?? _leaving,
          ),
        ),
      ),
    );
  }
}

/// 切换搜索模式时保留两个列表的滚动位置。隐藏的页不绘制、不响应操作。
class PigeonPageStack extends StatelessWidget {
  const PigeonPageStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      for (final (i, page) in children.indexed)
        TweenAnimationBuilder<double>(
          tween: Tween(begin: i == 0 ? 1 : 0, end: index == i ? 1 : 0),
          duration: PigeonMotion.duration(context, PigeonMotion.release),
          curve: Curves.easeInOut,
          builder: (_, opacity, child) => Offstage(
            offstage: index != i && opacity == 0,
            child: TickerMode(
              enabled: opacity > 0 || index == i,
              child: Opacity(opacity: opacity, child: child),
            ),
          ),
          child: ExcludeFocus(
            excluding: index != i,
            child: ExcludeSemantics(
              excluding: index != i,
              child: IgnorePointer(ignoring: index != i, child: page),
            ),
          ),
        ),
    ],
  );
}

/// 保留不确定进度的原生动画，已知进度的更新从当前可见值衔接。
class PigeonProgress extends StatelessWidget {
  const PigeonProgress({super.key, required this.value});

  final double? value;

  @override
  Widget build(BuildContext context) => value == null
      ? const LinearProgressIndicator()
      : TweenAnimationBuilder<double>(
          tween: Tween(end: value),
          duration: PigeonMotion.duration(context, PigeonMotion.release),
          curve: PigeonMotion.easeOut,
          builder: (_, progress, _) => LinearProgressIndicator(value: progress),
        );
}

/// 为已有手势的卡片提供按压反馈，不额外参与点击、长按或横滑的手势竞争。
class PigeonPress extends StatefulWidget {
  const PigeonPress({
    super.key,
    required this.child,
    this.scale = .985,
    this.enabled = true,
  });

  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<PigeonPress> createState() => _PigeonPressState();
}

class _PigeonPressState extends State<PigeonPress> {
  int? _pointer;
  Offset _start = Offset.zero;

  void _release(PointerEvent event) {
    if (event.pointer == _pointer) setState(() => _pointer = null);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (!widget.enabled ||
          event.buttons != kPrimaryButton ||
          _pointer != null) {
        return;
      }
      _start = event.position;
      setState(() => _pointer = event.pointer);
    },
    onPointerMove: (event) {
      if ((event.position - _start).distance > kTouchSlop) _release(event);
    },
    onPointerCancel: _release,
    onPointerUp: _release,
    child: PigeonMotion.pressScale(
      context,
      pressed: widget.enabled && _pointer != null,
      scale: widget.scale,
      child: widget.child,
    ),
  );
}

/// 切换收藏、播放等状态时图标在原位交替，避免按钮和旁边的文字跳动。
class PigeonAnimatedIcon extends StatelessWidget {
  const PigeonAnimatedIcon(this.icon, {super.key, this.size, this.color});

  final IconData icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: PigeonMotion.duration(context, PigeonMotion.release),
    reverseDuration: PigeonMotion.duration(context, PigeonMotion.press),
    switchInCurve: PigeonMotion.easeOut,
    transitionBuilder: _transition,
    child: Icon(icon, key: ValueKey(icon), size: size, color: color),
  );

  static Widget _transition(Widget child, Animation<double> progress) =>
      FadeTransition(
        opacity: progress,
        child: ScaleTransition(
          scale: progress.drive(Tween(begin: .72, end: 1)),
          child: child,
        ),
      );
}
