import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:edusync_ai/core/network/api_client.dart';
import 'package:edusync_ai/core/network/api_error.dart';
import 'package:flutter_test/flutter_test.dart';

class _Server implements HttpClientAdapter {
  _Server(this.status, this.code);

  final int status;
  final String code;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        jsonEncode({'code': code, 'message': 'Refused.'}),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}

void main() {
  late int signOuts;
  late int refreshes;

  setUp(() {
    signOuts = 0;
    refreshes = 0;
  });

  ApiClient client(int status, String code, {bool withToken = true}) =>
      ApiClient(
        baseUrl: 'http://api.test',
        dio: Dio(BaseOptions(baseUrl: 'http://api.test'))
          ..httpClientAdapter = _Server(status, code),
        tokenProvider: () async => withToken ? 'token' : null,
        onAccessDenied: () async => signOuts++,
        onForbidden: () => refreshes++,
      );

  test('a deactivated account ends the session (SEC-13)', () async {
    await expectLater(
      client(403, 'access_denied').getJson('/courses'),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'access_denied')),
    );
    expect(signOuts, 1);
    expect(refreshes, 0);
  });

  test('a refused action reloads the profile (role may have changed)',
      () async {
    await expectLater(
      client(403, 'forbidden').getJson('/admin/users'),
      throwsA(isA<ApiError>()),
    );
    expect(refreshes, 1);
    expect(signOuts, 0);
  });

  test('the temporary-password refusal changes nothing here', () async {
    await expectLater(
      client(403, 'password_change_required').getJson('/courses'),
      throwsA(isA<ApiError>()),
    );
    expect(signOuts, 0);
    expect(refreshes, 0);
  });

  test('requests without a token are left alone', () async {
    await expectLater(
      client(403, 'access_denied', withToken: false).getJson('/x'),
      throwsA(isA<ApiError>()),
    );
    expect(signOuts, 0);
  });

  test('other errors are left alone', () async {
    for (final status in [404, 409, 500]) {
      await expectLater(
        client(status, 'access_denied').getJson('/x'),
        throwsA(isA<ApiError>()),
      );
    }
    expect(signOuts, 0);
    expect(refreshes, 0);
  });
}
