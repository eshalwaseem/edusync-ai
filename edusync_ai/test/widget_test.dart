import 'package:edusync_ai/app.dart';
import 'package:edusync_ai/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_auth_gateway.dart';

void main() {
  testWidgets('signed-out app opens on the login screen', (tester) async {
    final gateway = FakeAuthGateway();
    await tester.pumpWidget(
      EduSyncApp(
        authGateway: gateway,
        apiClient: ApiClient(
          baseUrl: 'http://localhost/api/v1/',
          tokenProvider: gateway.accessToken,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sign in to your university'), findsOneWidget);
  });
}