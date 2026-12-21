// S1-14 smoke test: the real app boots and shows its first screen.
//
// No Supabase, no network: the auth gateway is an in-memory fake with no
// session, and the API client is never called while signed out.
import 'dart:async';

import 'package:edusync_ai/app.dart';
import 'package:edusync_ai/core/network/api_client.dart';
import 'package:edusync_ai/features/auth/data/auth_gateway.dart';
import 'package:edusync_ai/features/login/view/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _SignedOutAuthGateway implements AuthGateway {
  final _sessions = StreamController<bool>.broadcast();

  @override
  bool get hasSession => false;

  @override
  Stream<bool> get sessionChanges => _sessions.stream;

  @override
  Future<String?> accessToken() async => null;

  @override
  Future<void> signInWithPassword({
    required String email,
    required String password,
  }) async =>
      throw const SignInFailure();

  @override
  Future<void> signOut() async {}
}

void main() {
  testWidgets('EduSyncApp boots to the login screen when signed out',
      (tester) async {
    await tester.pumpWidget(
      EduSyncApp(
        authGateway: _SignedOutAuthGateway(),
        apiClient: ApiClient(
          baseUrl: 'http://localhost/api/v1/',
          tokenProvider: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Root widget and app shell.
    expect(find.byType(EduSyncApp), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);

    // The router sent a signed-out user from the splash screen to login.
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text('Sign in to your university'), findsOneWidget);
    expect(find.byKey(const Key('login_email')), findsOneWidget);
    expect(find.byKey(const Key('login_password')), findsOneWidget);

    // No build, layout or overflow errors while rendering.
    expect(tester.takeException(), isNull);
  });
}
