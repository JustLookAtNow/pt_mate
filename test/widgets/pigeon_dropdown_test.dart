import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pt_mate/widgets/pigeon_dropdown.dart';
import 'package:pt_mate/widgets/pigeon.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('普通下拉框使用文字选项、保留校验和禁用状态 $brightness', (tester) async {
      final form = GlobalKey<FormState>();
      String? choice;
      bool enabled = true;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: Form(
              key: form,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 280,
                    child: PigeonDropdown<String>(
                      initialValue: choice,
                      validator: (value) => value == null ? '请选择网站类型' : null,
                      items: const [
                        DropdownMenuItem(value: 'a', child: Text('站点 A')),
                        DropdownMenuItem(value: 'b', child: Text('站点 B')),
                      ],
                      onChanged: enabled
                          ? (value) => setState(() => choice = value)
                          : null,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(form.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      expect(find.text('请选择网站类型'), findsOneWidget);
      await tester.tap(find.byType(PigeonDropdown<String>));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.folder_outlined), findsNothing);
      await tester.tap(find.text('站点 B'));
      await tester.pumpAndSettle();
      expect(choice, 'b');
      expect(form.currentState!.validate(), isTrue);
      await tester.tap(find.text('站点 B'));
      await tester.pumpAndSettle();
      expect(find.byType(PigeonCheck), findsOneWidget);
      await tester.tap(find.text('站点 A'));
      await tester.pumpAndSettle();
      rebuild(() => enabled = false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('站点 A'));
      await tester.pumpAndSettle();
      expect(find.text('站点 B'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
