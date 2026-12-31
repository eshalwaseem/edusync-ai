import 'package:edusync_ai/features/auth/widgets/password_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, {String? error}) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: PasswordField(
                label: 'New password',
                errorText: error,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

  bool hidden(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText)).obscureText;

  testWidgets('the eye button shows and hides the password', (tester) async {
    await pump(tester);
    expect(hidden(tester), isTrue);

    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(hidden(tester), isFalse);

    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(hidden(tester), isTrue);
  });

  testWidgets('a long error message wraps instead of being cut off',
      (tester) async {
    const message =
        'Your new password must be different from your temporary password.';
    await pump(tester, error: message);

    final text = tester.widget<Text>(find.text(message));
    expect(text.maxLines, greaterThan(1));
    // Two lines tall at this width, not one line ending in "…".
    expect(tester.getSize(find.text(message)).height, greaterThan(20));
  });
}
