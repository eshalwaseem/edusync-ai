import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/features/auth/data/auth_gateway.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseClient client;

  setUp(() => client = SupabaseClient('https://test-project.supabase.co', 'anon-key'));
  tearDown(() => client.dispose());

  SupabaseAuthGateway gateway(SignInApi signIn) =>
      SupabaseAuthGateway(client, signIn: signIn);

  Matcher failureWith(String? message) => throwsA(
        isA<SignInFailure>().having((f) => f.message, 'message', message),
      );

  test('sends the email and password to the backend', () async {
    final calls = <(String, String)>[];
    final g = gateway((email, password) async {
      calls.add((email, password));
      throw const ApiError(code: 'invalid_credentials', message: 'No.', statusCode: 401);
    });

    await expectLater(
      g.signInWithPassword(email: 'a@dsu.edu.pk', password: 'pw'),
      throwsA(isA<SignInFailure>()),
    );
    expect(calls.single, ('a@dsu.edu.pk', 'pw'));
  });

  test('wrong password gives no message, so the generic one is shown', () {
    final g = gateway((_, _) async => throw const ApiError(
          code: 'invalid_credentials',
          message: 'We could not sign you in.',
          statusCode: 401,
        ));
    expect(g.signInWithPassword(email: 'a@dsu.edu.pk', password: 'x'), failureWith(null));
  });

  for (final code in ['account_locked', 'rate_limited', 'network_error', 'timeout']) {
    test('$code message is shown to the user (AUTH-08)', () {
      final g = gateway((_, _) async => throw ApiError(
            code: code,
            message: 'Message for $code',
            statusCode: 429,
          ));
      expect(
        g.signInWithPassword(email: 'a@dsu.edu.pk', password: 'x'),
        failureWith('Message for $code'),
      );
    });
  }

  test('an answer without a session is a failure', () {
    final g = gateway((_, _) async => <String, dynamic>{'access_token': 'a'});
    expect(g.signInWithPassword(email: 'a@dsu.edu.pk', password: 'x'), failureWith(null));
  });
}
