import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/widgets/site_selection_dialog.dart';
import 'package:pt_mate/widgets/pigeon.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const sites = [
    SiteConfig(
      id: 'current',
      name: '当前站点',
      baseUrl: 'https://current.example/',
    ),
    SiteConfig(id: 'other', name: '其他站点', baseUrl: 'https://other.example/'),
  ];

  setUp(() {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      StorageKeys.healthStatuses: jsonEncode({
        'current': HealthStatus(ok: true, updatedAt: now).toJson(),
        'other': HealthStatus(
          ok: false,
          message: '连接超时',
          updatedAt: now,
        ).toJson(),
      }),
    });
    StorageService.instance.resetForTest();
  });

  tearDown(() => StorageService.instance.resetForTest());

  for (final size in [const Size(320, 720), const Size(1280, 720)]) {
    testWidgets('切站保留搜索和选中状态，列表显示健康状态 ${size.width}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? returnedSite;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                returnedSite = await SiteSelectionDialog.show(
                  context,
                  sites: sites,
                  activeSiteId: 'current',
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      void checkMarks({bool grid = true}) {
        final active = find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.selected == true &&
              widget.properties.value == '正常',
        );
        final inactive = find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.selected == false &&
              widget.properties.value == '离线',
        );
        expect(active, findsOneWidget);
        expect(inactive, findsOneWidget);
        if (!grid) {
          expect(find.text('正常'), findsOneWidget);
          expect(find.text('离线'), findsOneWidget);
          expect(find.byType(PigeonCheck), findsOneWidget);
          return;
        }
        for (final tile in [active, inactive]) {
          final stateMark = find.descendant(
            of: tile,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Positioned && widget.top == 6 && widget.left == 6,
            ),
          );
          expect(stateMark, findsOneWidget);
          expect(
            tester.getTopLeft(stateMark) - tester.getTopLeft(tile),
            const Offset(6, 6),
          );
        }

        final check = find.byType(PigeonCheck);
        expect(check, findsOneWidget);
        expect(
          tester.getTopRight(check) - tester.getTopRight(active),
          const Offset(-5, 5),
        );
        expect(find.text('正常'), findsNothing);
        expect(find.text('离线'), findsNothing);
      }

      expect(
        find.byType(size.width > 768 ? Dialog : BottomSheet),
        findsOneWidget,
      );
      expect(find.byType(GridView), findsOneWidget);
      checkMarks();

      await tester.tap(find.byTooltip('列表视图'));
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsOneWidget);
      expect(
        find.text('current.example'),
        size.width > 768 ? findsOneWidget : findsNothing,
      );
      checkMarks(grid: false);

      await tester.enterText(find.byType(TextField), 'other.example');
      await tester.pumpAndSettle();
      expect(find.text('当前站点'), findsNothing);
      expect(find.byType(PigeonCheck), findsNothing);
      await tester.tap(find.text('其他站点'));
      await tester.pumpAndSettle();
      expect(returnedSite, 'other');
      expect(tester.takeException(), isNull);
    });
  }
}
