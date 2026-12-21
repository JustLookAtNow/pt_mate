import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pt_mate/pages/about_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final size in const [
    Size(320, 568),
    Size(393, 852),
    Size(769, 600),
    Size(1280, 800),
  ]) {
    testWidgets('关于页布局与操作 $size', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      var checks = 0;
      String? url;
      var copied = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AboutContent(
              version: 'v2.29.9+42',
              onCheckUpdate: () => checks++,
              onOpenUrl: (value) => url = value,
              onCopyVersion: () => copied = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('v2.29.9+42'), findsOneWidget);
      final check = find.text('检查更新');
      final github = find.text('GitHub');
      final first = tester.getCenter(find.byType(FilledButton));
      final second = tester.getCenter(find.byType(OutlinedButton));
      if (size.width > 768) {
        expect(first.dx, lessThan(second.dx));
        expect(first.dy, closeTo(second.dy, 1));
      } else {
        expect(first.dy, lessThan(second.dy));
        expect(first.dx, closeTo(second.dx, 1));
      }
      await tester.ensureVisible(check);
      await tester.tap(check);
      expect(checks, 1);
      await tester.ensureVisible(github);
      await tester.tap(github);
      expect(url, 'https://github.com/JustLookAtNow/pt_mate');
      expect(find.byTooltip('更多'), findsNothing);
      expect(find.text('接收 Beta / RC 更新'), findsOneWidget);
      await tester.ensureVisible(find.text('复制版本信息'));
      expect(find.byType(SwitchListTile), findsOneWidget);
      await tester.tap(find.text('复制版本信息'));
      await tester.pumpAndSettle();
      expect(copied, isTrue);
      await tester.ensureVisible(find.text('反馈问题'));
      await tester.tap(find.text('反馈问题'));
      expect(url, endsWith('/issues'));
      expect(tester.takeException(), isNull);
    });
  }
}
