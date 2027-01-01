import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/theme/pigeon_motion.dart';
import 'package:pt_mate/widgets/pigeon_notice.dart';
import 'package:pt_mate/utils/notification_helper.dart';

void main() {
  const toast = Key('notification_helper_toast');

  double opacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find
            .ancestor(
              of: find.byKey(toast),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;

  for (final bottom in [true, false]) {
    testWidgets(bottom ? '底部通知上浮后向下退出' : '顶部通知下滑后向上退出', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const _NotificationTestApp());
      final context = tester.element(find.byType(Scaffold));
      if (bottom) {
        NotificationHelper.showInfo(context, '提示');
      } else {
        NotificationHelper.showWarning(context, '警告');
      }
      await tester.pump();
      await tester.pump();
      double y() => tester.getCenter(find.byKey(toast)).dy;
      final start = y();
      await tester.pump(PigeonMotion.enter ~/ 2);
      final middle = y();
      expect(opacity(tester), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      final end = y();
      expect(middle, bottom ? lessThan(start) : greaterThan(start));
      expect(end, bottom ? lessThan(middle) : greaterThan(middle));
      await tester.tap(find.byTooltip('关闭'));
      await tester.pump();
      await tester.pump(PigeonMotion.exit ~/ 2);
      expect(y(), bottom ? greaterThan(end) : lessThan(end));
      expect(opacity(tester), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(find.byKey(toast), findsNothing);
      await _cleanupNotification(tester);
    });
  }

  testWidgets('连续替换保留浮层和退出进度，旧操作立即失效', (tester) async {
    await tester.pumpWidget(const _NotificationTestApp());
    final context = tester.element(find.byType(Scaffold));
    var attempts = 0;
    NotificationHelper.showError(
      context,
      '旧消息',
      action: (
        label: '重试',
        onPressed: () {
          attempts++;
        },
      ),
    );
    await tester.pumpAndSettle();
    final oldAction = tester
        .widget<PigeonNotice>(find.byType(PigeonNotice))
        .action!;
    NotificationHelper.showInfo(context, '中间消息');
    NotificationHelper.showSuccess(context, '新消息');
    oldAction.onPressed();
    expect(attempts, 0);
    await tester.pump();
    expect(find.text('旧消息'), findsNothing);
    expect(find.text('中间消息'), findsNothing);
    expect(find.text('新消息'), findsOneWidget);
    expect(opacity(tester), 1);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    await tester.pump(PigeonMotion.exit ~/ 2);
    final previous = opacity(tester);
    expect(previous, inExclusiveRange(0, 1));
    NotificationHelper.showInfo(context, '最新消息');
    await tester.pump();
    expect(opacity(tester), previous);
    expect(find.byType(PigeonNotice), findsOneWidget);
    expect(find.text('最新消息'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(opacity(tester), 1);
    await _cleanupNotification(tester);
  });

  testWidgets('减少动态效果时直接显示和关闭', (tester) async {
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await tester.pumpWidget(const _NotificationTestApp());
    NotificationHelper.showInfo(tester.element(find.byType(Scaffold)), '提示');
    await tester.pump();
    await tester.pump();
    expect(opacity(tester), 1);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    expect(find.byKey(toast), findsNothing);
    await _cleanupNotification(tester);
  });

  testWidgets('小屏短提示高于安全区和键盘 64 dp', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const _NotificationTestApp());
    final context = tester.element(find.byType(Scaffold));
    NotificationHelper.showSuccess(context, '任务已暂停');
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byKey(toast)).dy, 852 - 24 - 64);
    tester.view.padding = FakeViewPadding.zero;
    tester.view.viewInsets = const FakeViewPadding(bottom: 310);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byKey(toast)).dy, 852 - 310 - 64);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byKey(toast), findsNothing);
    await _cleanupNotification(tester);
  });

  testWidgets('桌面顶部居中，报错原因与重试分开显示', (tester) async {
    await tester.pumpWidget(const _NotificationTestApp());
    var attempts = 0;
    NotificationHelper.showError(
      tester.element(find.byType(Scaffold)),
      '刷新失败：连接超时',
      action: (
        label: '重试',
        onPressed: () {
          attempts++;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('刷新失败'), findsOneWidget);
    expect(find.text('连接超时'), findsOneWidget);
    final rect = tester.getRect(find.byKey(toast));
    expect(rect.top, 12);
    expect(rect.center.dx, 400);
    expect(rect.width, 520);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.byKey(toast), findsNothing);
    await _cleanupNotification(tester);
  });

  testWidgets('窄屏大字号警告可关闭', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(theme: ThemeData.dark(), home: const Scaffold()),
    );
    NotificationHelper.showWarning(
      tester.element(find.byType(Scaffold)),
      '登录已过期',
      detail: '请重新登录 M-Team',
      action: (label: '去登录', onPressed: () {}),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('去登录').hitTestable(), findsOneWidget);
    await _cleanupNotification(tester);
  });

  testWidgets('长文本通知使用固定圆角并限制最大行数', (tester) async {
    await tester.pumpWidget(const _NotificationTestApp());

    await tester.tap(find.byKey(const Key('show_long')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const Key('notification_helper_toast')), findsOneWidget);

    final material = tester.widget<Material>(
      find.byKey(const Key('notification_helper_toast')),
    );
    final shape = material.shape! as RoundedRectangleBorder;
    expect(
      shape.borderRadius,
      equals(const BorderRadius.all(Radius.circular(18))),
    );

    final text = tester.widget<Text>(
      find.byKey(const Key('notification_helper_message')),
    );
    expect(text.maxLines, 4);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);

    await _cleanupNotification(tester);
  });

  testWidgets('通知会自动消失', (tester) async {
    await tester.pumpWidget(const _NotificationTestApp());

    await tester.tap(find.byKey(const Key('show_short')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('短通知'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('短通知'), findsNothing);

    await _cleanupNotification(tester);
  });

  testWidgets('通知显示期间不会阻塞底部 FAB 点击', (tester) async {
    await tester.pumpWidget(const _NotificationTestApp());

    await tester.tap(find.byKey(const Key('show_short')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byKey(const Key('fab')));
    await tester.pump();

    expect(find.text('fab taps: 1'), findsOneWidget);

    await _cleanupNotification(tester);
  });

  testWidgets('通知可以手动滑动关闭', (tester) async {
    await tester.pumpWidget(const _NotificationTestApp());

    await tester.tap(find.byKey(const Key('show_long')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const Key('notification_helper_toast')), findsOneWidget);

    await tester.fling(
      find.byKey(const Key('notification_helper_toast')),
      const Offset(0, -120),
      800,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const Key('notification_helper_toast')), findsNothing);

    await _cleanupNotification(tester);
  });

  testWidgets('新通知会替换旧通知', (tester) async {
    await tester.pumpWidget(const _NotificationTestApp());

    await tester.tap(find.byKey(const Key('show_first')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('第一条通知'), findsOneWidget);

    await tester.tap(find.byKey(const Key('show_second')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('第一条通知'), findsNothing);
    expect(find.text('第二条通知'), findsOneWidget);

    await _cleanupNotification(tester);
  });
}

Future<void> _cleanupNotification(WidgetTester tester) async {
  NotificationHelper.resetForTest();
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

class _NotificationTestApp extends StatefulWidget {
  const _NotificationTestApp();

  @override
  State<_NotificationTestApp> createState() => _NotificationTestAppState();
}

class _NotificationTestAppState extends State<_NotificationTestApp> {
  static const _longMessage =
      '这是一条很长很长的通知消息，用来验证顶部通知在多行场景下不会出现文字越界，同时圆角仍然保持稳定，不会变成左右两端的半圆胶囊样式。';

  int _fabTaps = 0;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: Builder(
            builder: (context) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ElevatedButton(
                    key: const Key('show_short'),
                    onPressed: () {
                      NotificationHelper.showInfo(
                        context,
                        '短通知',
                        duration: const Duration(milliseconds: 500),
                      );
                    },
                    child: const Text('show_short'),
                  ),
                  ElevatedButton(
                    key: const Key('show_long'),
                    onPressed: () {
                      NotificationHelper.showInfo(
                        context,
                        _longMessage,
                        duration: const Duration(seconds: 2),
                      );
                    },
                    child: const Text('show_long'),
                  ),
                  ElevatedButton(
                    key: const Key('show_first'),
                    onPressed: () {
                      NotificationHelper.showInfo(
                        context,
                        '第一条通知',
                        duration: const Duration(seconds: 2),
                      );
                    },
                    child: const Text('show_first'),
                  ),
                  ElevatedButton(
                    key: const Key('show_second'),
                    onPressed: () {
                      NotificationHelper.showError(
                        context,
                        '第二条通知',
                        duration: const Duration(seconds: 2),
                      );
                    },
                    child: const Text('show_second'),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('fab taps: $_fabTaps'),
                  ),
                ],
              );
            },
          ),
        ),
        floatingActionButton: FloatingActionButton(
          key: const Key('fab'),
          onPressed: () {
            setState(() {
              _fabTaps++;
            });
          },
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}
