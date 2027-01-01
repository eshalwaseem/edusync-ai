// AUTH-T1, AUTH-T2 (AC-AUTH-4, AC-AUTH-5): the real gateway and Supabase client against a
// local server that answers as Supabase Auth does. Only the server is replaced.
import 'dart:convert';
import 'dart:io';

import 'package:edusync_ai/core/config/auth_links.dart';
import 'package:edusync_ai/features/auth/data/auth_gateway.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MemoryStorage extends GotrueAsyncStorage {
  final values = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => values[key];

  @override
  Future<void> setItem({required String key, required String value}) async =>
      values[key] = value;

  @override
  Future<void> removeItem({required String key}) async => values.remove(key);
}

class _Request {
  _Request(this.route, this.query, this.body, this.authorization);

  final String route;
  final Map<String, String> query;
  final Map<String, dynamic> body;
  final String? authorization;
}

/// Answers by route, e.g. 'POST /token?pkce'. Each answer is (status, body).
class _SupabaseAuthServer {
  late final HttpServer _server;
  final answers = <String, (int, Map<String, dynamic>)>{};
  final requests = <_Request>[];

  String get url => 'http://${_server.address.host}:${_server.port}';

  Iterable<_Request> to(String route) => requests.where((r) => r.route == route);

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final text = await utf8.decoder.bind(request).join();
      final grant = request.uri.queryParameters['grant_type'];
      final path = request.uri.path.replaceFirst('/auth/v1', '');
      final route = '${request.method} $path${grant == null ? '' : '?$grant'}';
      requests.add(
        _Request(
          route,
          request.uri.queryParameters,
          text.isEmpty ? {} : jsonDecode(text) as Map<String, dynamic>,
          request.headers.value('authorization'),
        ),
      );
      final (status, body) = answers[route] ?? (404, {'msg': 'No answer for $route'});
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..headers.set('x-supabase-api-version', '2024-01-01')
        ..write(jsonEncode(body));
      await request.response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

const _user = {
  'id': '00000000-0000-0000-0000-000000000001',
  'aud': 'authenticated',
  'email': 'student@dsu.edu.pk',
  'created_at': '2027-01-01T00:00:00Z',
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{},
};

String _token(String name, Duration validFor) {
  String part(Map<String, Object> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final expiry = DateTime.now().add(validFor).millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${part({'sub': _user['id']!, 'name': name, 'exp': expiry})}.signature';
}

(int, Map<String, dynamic>) _session(
  String accessToken, {
  String refreshToken = 'refresh-1',
}) =>
    (
      200,
      {
        'access_token': accessToken,
        'refresh_token': refreshToken,
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': _user,
      },
    );

(int, Map<String, dynamic>) _refused(int status, String code) =>
    (status, {'code': code, 'message': 'Refused: $code'});

void main() {
  late _SupabaseAuthServer server;
  late SupabaseClient client;
  late SupabaseAuthGateway gateway;
  late List<ResetLink> links;
  late List<bool> sessionChanges;

  setUp(() async {
    server = _SupabaseAuthServer();
    await server.start();
    client = SupabaseClient(
      server.url,
      'anon-key',
      authOptions: AuthClientOptions(
        autoRefreshToken: false,
        pkceAsyncStorage: _MemoryStorage(),
      ),
    );
    gateway = SupabaseAuthGateway(
      client,
      signIn: (_, _) async => {'refresh_token': 'from-backend'},
    );
    links = [];
    sessionChanges = [];
    final a = gateway.resetLinks.listen(links.add);
    final b = gateway.sessionChanges.listen(sessionChanges.add);
    addTearDown(() async {
      await a.cancel();
      await b.cancel();
      await client.dispose();
      await server.stop();
    });
  });

  /// What supabase_flutter does when the phone opens the app from a link.
  Future<void> openLink(String query) async {
    try {
      await client.auth.getSessionFromUrl(
        Uri.parse('${AuthLinks.resetPassword}?$query'),
      );
    } on AuthException catch (error, stackTrace) {
      // ignore: invalid_use_of_internal_member
      client.auth.notifyException(error, stackTrace);
    }
    await pumpEventQueue();
  }

  Future<void> signIn(String accessToken) async {
    server.answers['POST /token?refresh_token'] = _session(accessToken);
    await gateway.signInWithPassword(email: 'student@dsu.edu.pk', password: 'pw');
  }

  Matcher resetFailure(String text) => throwsA(
        isA<PasswordResetFailure>()
            .having((f) => f.message, 'message', contains(text)),
      );

  group('requesting a reset link', () {
    test('asks Supabase to send a link that opens the app', () async {
      server.answers['POST /recover'] = (200, {});

      await gateway.requestPasswordReset('student@dsu.edu.pk');

      final request = server.to('POST /recover').single;
      expect(request.body['email'], 'student@dsu.edu.pk');
      expect(request.query['redirect_to'], AuthLinks.resetPassword);
      expect(request.body['code_challenge'], isNotEmpty);
      expect(gateway.hasSession, isFalse);
    });

    test('too many requests and other refusals never mention the account', () async {
      server.answers['POST /recover'] = _refused(429, 'over_email_send_rate_limit');
      await expectLater(
        gateway.requestPasswordReset('student@dsu.edu.pk'),
        resetFailure('Too many reset emails'),
      );
      server.answers['POST /recover'] = _refused(400, 'user_not_found');
      await expectLater(
        gateway.requestPasswordReset('nobody@dsu.edu.pk'),
        resetFailure('We could not send the email. Please try again.'),
      );
    });
  });

  group('opening a reset link', () {
    setUp(() async {
      server.answers['POST /recover'] = (200, {});
      await gateway.requestPasswordReset('student@dsu.edu.pk');
    });

    test('a valid link allows a new password to be saved', () async {
      final token = _token('reset', const Duration(hours: 1));
      server.answers['POST /token?pkce'] = _session(token);
      server.answers['PUT /user'] = (200, _user);

      await openLink('code=valid-code');
      expect(links, [ResetLink.opened]);
      await gateway.setNewPassword('New-Password-1');

      expect(server.to('POST /token?pkce').single.body['auth_code'], 'valid-code');
      final saved = server.to('PUT /user').single;
      expect(saved.body['password'], 'New-Password-1');
      expect(saved.authorization, 'Bearer $token');
    });

    test('an expired link is reported and opens no session', () async {
      await openLink(
        'error=access_denied&error_code=otp_expired'
        '&error_description=Email+link+is+invalid+or+has+expired',
      );
      expect(links, [ResetLink.invalid]);
      expect(gateway.hasSession, isFalse);
      expect(server.to('POST /token?pkce'), isEmpty);
    });

    test('a link works once: the second time it is invalid', () async {
      server.answers['POST /token?pkce'] =
          _session(_token('reset', const Duration(hours: 1)));
      await openLink('code=one-time');
      await gateway.signOut();

      server.answers['POST /token?pkce'] = _refused(404, 'flow_state_not_found');
      await openLink('code=one-time');

      expect(links, [ResetLink.opened, ResetLink.invalid]);
      expect(gateway.hasSession, isFalse);
    });

    test('a tampered code is refused', () async {
      server.answers['POST /token?pkce'] = _refused(400, 'bad_code_verifier');
      await openLink('code=tampered');
      expect(links, [ResetLink.invalid]);
      expect(gateway.hasSession, isFalse);
    });
  });

  test('a link requested on another phone is refused (PKCE)', () async {
    server.answers['POST /token?pkce'] =
        _session(_token('reset', const Duration(hours: 1)));
    await openLink('code=someone-elses');
    expect(links, [ResetLink.invalid]);
    expect(gateway.hasSession, isFalse);
    expect(server.requests, isEmpty);
  });

  group('saving the new password', () {
    test('without a reset session the link has expired', () async {
      await expectLater(
        gateway.setNewPassword('New-Password-1'),
        resetFailure('This reset link has expired'),
      );
      expect(server.requests, isEmpty);
    });

    for (final (status, code, text) in [
      (403, 'session_not_found', 'This reset link has expired'),
      (403, 'bad_jwt', 'This reset link has expired'),
      (422, 'same_password', 'must be different from your old password'),
      (422, 'weak_password', 'Choose a stronger password'),
      (400, 'something_else', 'We could not save your password'),
    ]) {
      test('$code is explained', () async {
        await signIn(_token('a', const Duration(hours: 1)));
        server.answers['PUT /user'] = _refused(status, code);
        await expectLater(
          gateway.setNewPassword('New-Password-1'),
          resetFailure(text),
        );
      });
    }
  });

  group('access token', () {
    test('sign-in uses the refresh token from the backend', () async {
      final token = _token('a', const Duration(hours: 1));
      await signIn(token);
      expect(
        server.to('POST /token?refresh_token').single.body['refresh_token'],
        'from-backend',
      );
      expect(await gateway.accessToken(), token);
      expect(sessionChanges.last, isTrue);
    });

    test('a valid token is reused, an expired one is refreshed first', () async {
      await signIn(_token('old', const Duration(hours: -1)));
      final fresh = _token('fresh', const Duration(hours: 1));
      server.answers['POST /token?refresh_token'] =
          _session(fresh, refreshToken: 'refresh-2');

      expect(await gateway.accessToken(), fresh);
      expect(await gateway.accessToken(), fresh);

      final refreshes = server.to('POST /token?refresh_token').toList();
      expect(refreshes, hasLength(2)); // sign-in, then one refresh
      expect(refreshes.last.body['refresh_token'], 'refresh-1');
    });

    test('when the refresh is refused the session is removed', () async {
      await signIn(_token('old', const Duration(hours: -1)));
      server.answers['POST /token?refresh_token'] =
          _refused(400, 'refresh_token_not_found');

      expect(await gateway.accessToken(), isNull);
      await pumpEventQueue();

      expect(gateway.hasSession, isFalse);
      expect(sessionChanges.last, isFalse);
    });

    test('logout removes the session and tells Supabase', () async {
      final token = _token('a', const Duration(hours: 1));
      await signIn(token);
      server.answers['POST /logout'] = (204, {});

      await gateway.signOut();
      await pumpEventQueue();

      expect(server.to('POST /logout').single.authorization, 'Bearer $token');
      expect(gateway.hasSession, isFalse);
      expect(await gateway.accessToken(), isNull);
      expect(await gateway.refreshAccessToken(), isNull);
      expect(sessionChanges.last, isFalse);
    });
  });
}
