import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:edusync_ai/features/auth/login_screen.dart';

void main() {
  group('Login Screen Tests', () {
    testWidgets('Login screen displays all fields', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: LoginScreen()),
      );

      expect(
        find.descendant(
          of: find.byType(ElevatedButton),
          matching: find.text('Login'),
        ),
        findsOneWidget,
      );
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
    });

    testWidgets('Successful login displays success message', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: LoginScreen()),
      );

      await tester.enterText(
        find.byKey(const Key('emailField')),
        'test@example.com',
      );

      await tester.enterText(
        find.byKey(const Key('passwordField')),
        '123456',
      );

      await tester.tap(
        find.descendant(
          of: find.byType(ElevatedButton),
          matching: find.text('Login'),
        ),
      );
      await tester.pump();

      expect(find.text('Login successful'), findsOneWidget);
    });

    testWidgets('Invalid credentials display error message', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: LoginScreen()),
      );

      await tester.enterText(
        find.byKey(const Key('emailField')),
        'wrong@example.com',
      );

      await tester.enterText(
        find.byKey(const Key('passwordField')),
        'wrong',
      );

      await tester.tap(
        find.descendant(
          of: find.byType(ElevatedButton),
          matching: find.text('Login'),
        ),
      );
      await tester.pump();

      expect(find.text('Invalid email or password'), findsOneWidget);
    });
  });
}