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
}
