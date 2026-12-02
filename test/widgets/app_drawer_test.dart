import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/widgets/app_drawer.dart';

void main() {
  for (final isFixedSidebar in [false, true]) {
    testWidgets('${isFixedSidebar ? '桌面侧栏' : '手机抽屉'}通过主页访问搜索，移除独立聚合导航', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppDrawer(currentRoute: '/', isFixedSidebar: isFixedSidebar),
          ),
        ),
      );

      expect(find.text('聚合搜索'), findsNothing);
      expect(find.text('主页'), findsOneWidget);
      expect(find.text('下载管理'), findsOneWidget);
      expect(find.text('站点配置'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
      expect(find.text('关于'), findsOneWidget);
      expect(
        find.text('PT Mate'),
        isFixedSidebar ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('手机抽屉品牌区贴顶并跟随主题，点击遮罩可关闭', (tester) async {
    await tester.binding.setSurfaceSize(const Size(409, 888));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final scaffoldKey = GlobalKey<ScaffoldState>();
    const statusBar = EdgeInsets.only(top: 40);

    Future<void> pumpDrawer(Color seed, Brightness brightness) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: seed,
              brightness: brightness,
            ),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(padding: statusBar, viewPadding: statusBar),
            child: child!,
          ),
          home: Scaffold(
            key: scaffoldKey,
            appBar: AppBar(),
            drawer: const AppDrawer(currentRoute: '/'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpDrawer(Colors.blue, Brightness.light);
    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();

    final brand = find.text('PT Mate');
    final mark = find.text('PT');
    final header = find.ancestor(
      of: brand,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).gradient is LinearGradient,
      ),
    );
    List<Color> colors() =>
        ((tester.widget<DecoratedBox>(header).decoration as BoxDecoration)
                    .gradient!
                as LinearGradient)
            .colors;

    expect(tester.getTopLeft(header).dy, 0);
    expect(tester.getSize(header).height, 160);
    expect(tester.getCenter(mark).dy, tester.getCenter(brand).dy);
    expect(tester.getCenter(mark).dx, lessThan(tester.getCenter(brand).dx));
    expect(
      tester.getBottomLeft(brand).dy,
      greaterThan(tester.getCenter(header).dy),
    );
    expect(find.byIcon(Icons.close), findsNothing);
    final lightColors = colors();
    expect(lightColors.first, isNot(lightColors.last));

    await pumpDrawer(Colors.green, Brightness.dark);
    expect(colors(), isNot(lightColors));
    await tester.tapAt(const Offset(385, 400));
    await tester.pumpAndSettle();
    expect(brand, findsNothing);
  });
}
