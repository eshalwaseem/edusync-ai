import 'package:edusync_ai/app.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_auth_gateway.dart';

void main() {
  testWidgets('signed-out app opens on the login screen', (tester) async {
    await tester.pumpWidget(EduSyncApp(authGateway: FakeAuthGateway()));
    await tester.pumpAndSettle();

    expect(find.text('Sign in to your university'), findsOneWidget);
  });
}
