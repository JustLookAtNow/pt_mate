import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pt_mate/pages/download_tasks_page.dart';
import 'package:pt_mate/widgets/pigeon.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final width in [320.0, 393.0, 769.0, 1280.0]) {
    testWidgets('下载器信息留在页头，刷新与排序并排且样式统一 $width', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 852);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: DownloadTasksPage()));
      await tester.pumpAndSettle();
      final header = find.byType(PigeonHeader);
      final refresh = find.widgetWithText(FilledButton, '刷新');
      final sort = find.widgetWithText(FilledButton, '排序');
      expect(
        find.descendant(of: header, matching: find.text('下载器设置')),
        findsOneWidget,
      );
      expect(refresh.hitTestable(), findsOneWidget);
      expect(find.descendant(of: header, matching: refresh), findsNothing);
      expect(
        tester.getCenter(refresh).dy,
        closeTo(tester.getCenter(find.byType(TextField)).dy, 1),
      );
      expect(tester.getCenter(refresh).dy, tester.getCenter(sort).dy);
      expect(
        tester.getTopLeft(refresh).dx,
        greaterThan(tester.getTopRight(sort).dx),
      );
      expect(tester.getSize(refresh), tester.getSize(sort));
      await tester.enterText(find.byType(TextField), '测试任务');
      await tester.pumpAndSettle();
      expect(find.byTooltip('清除搜索').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
