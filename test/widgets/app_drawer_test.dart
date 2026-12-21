import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/widgets/app_drawer.dart';
import 'package:pt_mate/widgets/pigeon.dart';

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
    final header = find.byType(PigeonSky);
    Finder asset(String name) => find.byWidgetPredicate((w) {
      if (w is! Image) return false;
      final image = w.image;
      final provider = image is ResizeImage ? image.imageProvider : image;
      return provider is AssetImage &&
          provider.assetName == 'assets/pigeon/$name.webp';
    });
    expect(tester.getTopLeft(header).dy, 0);
    expect(tester.getSize(header).height, 160);
    expect(
      tester.getCenter(asset('bird')).dx,
      lessThan(tester.getCenter(brand).dx),
    );
    expect(asset('dawn'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsNothing);
    await pumpDrawer(Colors.green, Brightness.dark);
    expect(asset('night'), findsOneWidget);
    await tester.tapAt(const Offset(385, 400));
    await tester.pumpAndSettle();
    expect(brand, findsNothing);
  });
}
