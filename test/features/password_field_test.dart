import 'package:carbon_credit/features/widgets/password_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('PasswordField keeps controller text and toggles visibility', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: PasswordField(controller: controller)),
    ));
    await tester.enterText(find.byType(TextFormField), 'Secret@12345');
    await tester.pump();
    expect(controller.text, 'Secret@12345');
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.obscureText, isTrue);
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    final editable2 = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable2.obscureText, isFalse);
    expect(controller.text, 'Secret@12345');
  });
}
