import 'package:edusync_ai/features/splash/view/view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('splash shows the brand and a loading indicator',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SplashPage()));

    expect(find.text('eduSync AI'), findsOneWidget);
    expect(find.text('University Workspace'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets(
      'a restored session that could not be checked offers retry and sign-out',
      (tester) async {
    var retries = 0;
    var signOuts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SplashPage(
          message: "Can't reach the server.",
          onRetry: () => retries++,
          onSignOut: () => signOuts++,
        ),
      ),
    );

    expect(find.text("Can't reach the server."), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.tap(find.text('Sign out'));
    expect(retries, 1);
    expect(signOuts, 1);
  });
}
