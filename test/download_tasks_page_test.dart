import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/pages/download_tasks_page.dart';
import 'package:pt_mate/services/downloader/downloader_models.dart';

void main() {
  for (final width in [320, 393, 769, 1200]) {
    testWidgets('下载管理在 $width dp 展示进度及任务操作', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), 700);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? action;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DownloadTaskList(
              tasks: [
                for (final state in ['downloading', 'pausedDL', 'stalledUP'])
                  DownloadTask.fromJson({
                    'state': state,
                    'hash': state,
                    'name': '蓝色星球 II 2160p WEB-DL 超长标题测试',
                    'progress': .68,
                    'tags': ['纪录片'],
                  }),
              ],
              onPause: (hash) => action = 'pause $hash',
              onResume: (hash) => action = 'resume $hash',
              onDelete: (task) => action = 'delete ${task.hash}',
            ),
          ),
        ),
      );
      expect(find.text('下载速度'), width > 768 ? findsOneWidget : findsNothing);
      for (final label in ['下载中', '已暂停', '做种中']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('68%'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byTooltip('恢复'));
      await tester.tap(find.byTooltip('恢复'));
      expect(action, 'resume pausedDL');
      await tester.tap(find.byTooltip('暂停').first);
      expect(action, 'pause downloading');
      await tester.tap(find.byTooltip('更多操作').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除任务'));
      await tester.pumpAndSettle();
      expect(action, 'delete downloading');
    });
  }
}
