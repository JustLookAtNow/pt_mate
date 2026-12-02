import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/widgets/app_accent.dart';
import 'package:pt_mate/widgets/responsive_layout.dart';

void main() {
  testWidgets('主题应用栏在手机和桌面保留渐变、纹理及操作按钮', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var actionPressed = false;

    Future<void> pumpPage(Size size, Color seed, Brightness brightness) async {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: seed,
              brightness: brightness,
            ),
          ),
          home: Builder(
            builder: (context) => ResponsiveLayout(
              appBar: buildAccentAppBar(
                context,
                title: const Text('页面标题'),
                actions: [
                  IconButton(
                    tooltip: '页面操作',
                    onPressed: () => actionPressed = true,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              body: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    List<Color> checkBanner() {
      final bar = tester.widget<AppBar>(find.byType(AppBar));
      expect(bar.backgroundColor, Colors.transparent);
      expect(bar.titleTextStyle?.color, Colors.white);
      expect(bar.actionsIconTheme?.color, Colors.white);
      expect(bar.systemOverlayStyle, SystemUiOverlayStyle.light);
      final paint = find.descendant(
        of: find.byType(AppAccentBanner),
        matching: find.byType(CustomPaint),
      );
      expect(tester.widget<CustomPaint>(paint).painter, isNotNull);
      final gradient =
          tester
                  .widget<DecoratedBox>(
                    find.descendant(
                      of: find.byType(AppAccentBanner),
                      matching: find.byType(DecoratedBox),
                    ),
                  )
                  .decoration
              as BoxDecoration;
      final colors = (gradient.gradient! as LinearGradient).colors;
      expect(colors.first, isNot(colors.last));
      return colors;
    }

    await pumpPage(const Size(409, 888), Colors.blue, Brightness.light);
    final lightColors = checkBanner();
    await tester.tap(find.byType(DrawerButton));
    await tester.pumpAndSettle();
    expect(find.text('主页'), findsOneWidget);
    tester.state<ScaffoldState>(find.byType(Scaffold)).closeDrawer();
    await tester.pumpAndSettle();

    await pumpPage(const Size(1440, 900), Colors.teal, Brightness.dark);
    expect(checkBanner(), isNot(lightColors));
    expect(find.byType(DrawerButton), findsNothing);
    expect(find.text('主页'), findsOneWidget);
    await tester.tap(find.byTooltip('页面操作'));
    expect(actionPressed, isTrue);
  });
}
