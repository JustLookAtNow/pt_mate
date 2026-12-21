import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/theme_manager.dart';
import 'package:pt_mate/widgets/pigeon_search_field.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('输入框沿用统一状态和圆角，搜索保留提交行为 dark=$dark', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final manager = ThemeManager(StorageService.instance);
      addTearDown(manager.dispose);
      final theme = dark ? manager.darkTheme : manager.lightTheme;
      final search = TextEditingController();
      addTearDown(search.dispose);
      String? query;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Column(
              children: [
                PigeonSearchField(
                  controller: search,
                  hint: '搜索任务',
                  onSubmitted: (value) => query = value,
                ),
                const TextField(
                  obscureText: true,
                  decoration: InputDecoration(labelText: '密钥'),
                ),
                DropdownButtonFormField<String>(
                  items: const [
                    DropdownMenuItem(value: 'a', child: Text('站点')),
                  ],
                  onChanged: null,
                ),
                const TextField(
                  maxLines: 3,
                  decoration: InputDecoration(errorText: '地址不能为空'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(InputDecorator);
      final inputs = tester.widgetList<InputDecorator>(fields).toList();
      expect(inputs, hasLength(4));
      for (final (i, field) in inputs.indexed) {
        final d = field.decoration;
        expect(d.filled, isTrue);
        final border = d.enabledBorder! as OutlineInputBorder;
        expect(border.borderRadius, BorderRadius.circular(i == 0 ? 32 : 14));
        expect(d.focusedBorder!.borderSide.width, 2);
        expect(d.errorBorder!.borderSide.color, theme.colorScheme.error);
      }
      expect(inputs[2].decoration.enabled, isFalse);
      await tester.tap(find.byType(TextField).first);
      await tester.enterText(find.byType(TextField).first, '山海');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(query, '山海');
      expect(tester.takeException(), isNull);
    });
  }
}
