import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/widgets/qb_speed_indicator.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('未配置下载器保留普通入口，失效的默认配置才显示错误', (tester) async {
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.resetForTest();
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: QbSpeedIndicator())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('未设置默认下载器'), findsOneWidget);
    expect(find.byIcon(Icons.download_outlined).hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.error_outline_rounded), findsNothing);

    await prefs.setString(StorageKeys.defaultDownloaderId, 'missing');
    await prefs.setString(StorageKeys.downloaderConfigs, '[{"id":"other"}]');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.download_outlined), findsNothing);
    final warning = find.byIcon(Icons.error_outline_rounded);
    expect(
      tester.widget<Icon>(warning).color,
      Theme.of(tester.element(warning)).colorScheme.error,
    );
    expect(
      tester.widget<IconButton>(find.byType(IconButton)).onPressed,
      isNotNull,
    );
  });
}
