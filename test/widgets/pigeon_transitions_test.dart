import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/pigeon_motion.dart';
import 'package:pt_mate/services/theme/theme_manager.dart';
import 'package:pt_mate/widgets/pigeon_transitions.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget child, {bool reduced = false, ThemeData? theme}) {
  return MaterialApp(
    theme: theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: child!,
    ),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  testWidgets('弹窗从中心下方淡入放大，退出走回原位并保留返回值', (tester) async {
    int? result;
    const key = Key('dialog');
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showPigeonDialog<int>(
                context: context,
                barrierDismissible: false,
                builder: (context) => Dialog(
                  key: key,
                  child: TextButton(
                    onPressed: () => Navigator.pop(context, 42),
                    child: const Text('确定'),
                  ),
                ),
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    );
    final dialog = find.byKey(key);
    double scale() => tester
        .widget<ScaleTransition>(
          find
              .ancestor(of: dialog, matching: find.byType(ScaleTransition))
              .first,
        )
        .scale
        .value;
    double opacity() => tester
        .widget<FadeTransition>(
          find
              .ancestor(of: dialog, matching: find.byType(FadeTransition))
              .first,
        )
        .opacity
        .value;
    await tester.tap(find.text('打开'));
    await tester.pump();
    final initial = scale();
    expect(initial, lessThan(1));
    expect(opacity(), 0);
    await tester.pump(PigeonMotion.enter ~/ 2);
    expect(scale(), inExclusiveRange(initial, 1));
    expect(opacity(), inExclusiveRange(0, 1));
    final entering = tester.getCenter(find.text('确定'));
    await tester.pumpAndSettle();
    expect(scale(), 1);
    expect(entering.dy, greaterThan(tester.getCenter(find.text('确定')).dy));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pump();
    await tester.pump(PigeonMotion.exit ~/ 2);
    expect(result, 42);
    expect(scale(), inExclusiveRange(initial, 1));
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });

  testWidgets('页内卡片收起即停止交互，中途反向展开保持当前高度', (tester) async {
    final visible = ValueNotifier(false);
    addTearDown(visible.dispose);
    var taps = 0;
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder(
          valueListenable: visible,
          builder: (_, show, child) => PigeonReveal(child: show ? child : null),
          child: SizedBox(
            width: 200,
            height: 80,
            child: TextButton(onPressed: () => taps++, child: const Text('重试')),
          ),
        ),
      ),
    );
    double height() => tester.getSize(find.byType(PigeonReveal)).height;
    expect(height(), 0);
    visible.value = true;
    await tester.pump();
    await tester.pump(PigeonMotion.enter ~/ 2);
    expect(height(), inExclusiveRange(0, 80));
    await tester.pumpAndSettle();
    expect(height(), 80);
    await tester.tap(find.text('重试'));
    expect(taps, 1);
    visible.value = false;
    await tester.pump();
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('重试').hitTestable(), findsNothing);
    await tester.pump(PigeonMotion.exit ~/ 2);
    final partial = height();
    expect(partial, inExclusiveRange(0, 80));
    visible.value = true;
    await tester.pump();
    expect(height(), closeTo(partial, .01));
    await tester.pumpAndSettle();
    expect(height(), 80);
    expect(find.text('重试').hitTestable(), findsOneWidget);
    visible.value = false;
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsNothing);
    expect(height(), 0);
  });

  testWidgets('胶囊与图标按下时缩小、松手恢复，禁用按钮保持静止且没有投影', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final manager = ThemeManager(StorageService.instance);
    addTearDown(manager.dispose);
    await tester.pumpWidget(
      _app(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton(onPressed: () {}, child: const Text('下载')),
            OutlinedButton(onPressed: () {}, child: const Text('刷新')),
            TextButton(onPressed: () {}, child: const Text('取消')),
            IconButton(onPressed: () {}, icon: const Icon(Icons.close_rounded)),
            const FilledButton(onPressed: null, child: Text('禁用')),
          ],
        ),
        theme: manager.lightTheme,
      ),
    );
    await tester.pumpAndSettle();
    for (final (label, disabled) in [
      (find.text('下载'), false),
      (find.text('刷新'), false),
      (find.text('取消'), false),
      (find.byIcon(Icons.close_rounded), false),
      (find.text('禁用'), true),
    ]) {
      final scale = find
          .ancestor(of: label, matching: find.byType(AnimatedScale))
          .first;
      double target() => tester.widget<AnimatedScale>(scale).scale;
      expect(target(), 1);
      final gesture = await tester.startGesture(tester.getCenter(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(target(), disabled ? equals(1) : lessThan(1));
      if (disabled) {
        final material = find
            .ancestor(of: label, matching: find.byType(Material))
            .first;
        expect(tester.widget<Material>(material).elevation, 0);
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(target(), 1);
    }
  });

  testWidgets('小屏底部面板从底部进入，遮罩关闭时原路退回', (tester) async {
    const sheet = Key('sheet');
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              sheetAnimationStyle: PigeonMotion.sheet(context),
              builder: (_) => const SizedBox(
                key: sheet,
                height: 240,
                width: double.infinity,
              ),
            ),
            child: const Text('选择站点'),
          ),
        ),
      ),
    );
    double top() => tester.getTopLeft(find.byKey(sheet)).dy;
    await tester.tap(find.text('选择站点'));
    await tester.pump();
    final bottom = top();
    await tester.pump(const Duration(milliseconds: 80));
    final entering = top();
    await tester.pumpAndSettle();
    final resting = top();
    expect(entering, inExclusiveRange(resting, bottom));
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(PigeonMotion.exit ~/ 2);
    expect(top(), inExclusiveRange(resting, bottom));
    await tester.pumpAndSettle();
    expect(find.byKey(sheet), findsNothing);
  });

  testWidgets('首次打开聚合页交叉淡入，返回时保留原列表位置', (tester) async {
    final page = ValueNotifier(0);
    final controller = ScrollController();
    addTearDown(page.dispose);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder(
          valueListenable: page,
          builder: (_, index, child) => PigeonPageStack(
            index: index,
            children: [
              child!,
              if (index == 1) const Center(child: Text('聚合')),
            ],
          ),
          child: ListView(
            controller: controller,
            children: const [SizedBox(height: 1400)],
          ),
        ),
      ),
    );
    controller.jumpTo(120);
    page.value = 1;
    await tester.pump();
    await tester.pump(PigeonMotion.release ~/ 2);
    final opacity = find.ancestor(
      of: find.text('聚合'),
      matching: find.byType(Opacity),
    );
    expect(
      tester.widget<Opacity>(opacity.first).opacity,
      inExclusiveRange(0, 1),
    );
    expect(find.byType(ListView).hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsNothing);
    page.value = 0;
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsOneWidget);
    expect(controller.offset, 120);
  });

  testWidgets('进度变化从当前帧过渡，不从零重新播放', (tester) async {
    double? progress() => tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value;
    await tester.pumpWidget(_app(const PigeonProgress(value: .2)));
    expect(progress(), .2);
    await tester.pumpWidget(_app(const PigeonProgress(value: .8)));
    await tester.pump(PigeonMotion.release ~/ 3);
    final midway = progress()!;
    expect(midway, inExclusiveRange(.2, .8));
    await tester.pumpWidget(_app(const PigeonProgress(value: 1)));
    expect(progress(), closeTo(midway, .001));
    await tester.pumpAndSettle();
    expect(progress(), 1);
  });

  testWidgets('减少动态效果时卡片同帧展开和移除', (tester) async {
    Widget card(bool visible) => _app(
      PigeonReveal(child: visible ? const Text('通知') : null),
      reduced: true,
    );
    await tester.pumpWidget(card(false));
    await tester.pumpWidget(card(true));
    expect(find.text('通知'), findsOneWidget);
    await tester.pumpWidget(card(false));
    expect(find.text('通知'), findsNothing);
  });

  testWidgets('按压卡片后开始拖动，手指未抬起也会恢复原尺寸', (tester) async {
    await tester.pumpWidget(
      _app(
        const PigeonPress(
          child: ColoredBox(
            color: Colors.white,
            child: SizedBox.square(dimension: 120),
          ),
        ),
      ),
    );
    double scale() =>
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PigeonPress)),
    );
    await tester.pumpAndSettle();
    expect(scale(), lessThan(1));
    await gesture.moveBy(const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(scale(), 1);
    await gesture.cancel();
  });

  testWidgets('减少动态效果时跳过弹窗、底部面板、菜单和按压位移', (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => PigeonPress(
            child: TextButton(
              onPressed: () => showPigeonDialog<void>(
                context: context,
                builder: (context) => const AlertDialog(title: Text('已打开')),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
        reduced: true,
      ),
    );
    final target = find.text('打开');
    final context = tester.element(target);
    expect(PigeonMotion.sheet(context), AnimationStyle.noAnimation);
    expect(PigeonMotion.menu(context), AnimationStyle.noAnimation);
    final gesture = await tester.startGesture(tester.getCenter(target));
    await tester.pump();
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
    await gesture.up();
    await tester.pump();
    final route = ModalRoute.of(tester.element(find.text('已打开')))!;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.text('已打开'), findsNothing);
  });
}
