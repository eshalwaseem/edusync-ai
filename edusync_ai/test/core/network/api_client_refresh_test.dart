import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:edusync_ai/core/network/api_client.dart';
import 'package:edusync_ai/core/network/api_error.dart';
import 'package:flutter_test/flutter_test.dart';

class _Server implements HttpClientAdapter {
  final answers = <(int, Map<String, dynamic>)>[];
  final seen = <RequestOptions>[];

  final tokens = <String?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen.add(options);
    tokens.add(options.headers['Authorization'] as String?);
    final (status, body) = answers.removeAt(0);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _rejected = (
  401,
  {'code': 'unauthenticated', 'message': 'Please sign in again.'}
);
const _ok = (200, {'ok': true});

void main() {
  late _Server server;
  late String? currentToken;
  late int refreshes;
  late int rejections;
  late Future<String?> Function() refresh;

  ApiClient client({bool withToken = true}) => ApiClient(
        baseUrl: 'http://api.test',
        dio: Dio(BaseOptions(baseUrl: 'http://api.test'))
          ..httpClientAdapter = server,
        tokenProvider: () async => withToken ? currentToken : null,
        refreshToken: () {
          refreshes++;
          return refresh();
        },
        onSessionRejected: () async => rejections++,
      );

  setUp(() {
    server = _Server();
    currentToken = 'old-token';
    refreshes = 0;
    rejections = 0;
    refresh = () async => currentToken = 'new-token';
  });

  test('a refused token is refreshed once and the request repeated', () async {
    server.answers.addAll([_rejected, _ok]);

    final body = await client().getJson('/me');

    expect(body, {'ok': true});
    expect(refreshes, 1);
    expect(rejections, 0);
    expect(server.tokens, ['Bearer old-token', 'Bearer new-token']);
  });

  test('when the session cannot be refreshed, the user is signed out',
      () async {
    refresh = () async => null;
    server.answers.add(_rejected);

    await expectLater(
      client().getJson('/me'),
      throwsA(isA<ApiError>().having((e) => e.statusCode, 'status', 401)),
    );
    expect(rejections, 1);
    expect(server.seen, hasLength(1)); // not repeated
  });

  test('a token refused again after the refresh also signs out', () async {
    server.answers.addAll([_rejected, _rejected]);

    await expectLater(client().getJson('/me'), throwsA(isA<ApiError>()));
    expect(refreshes, 1); // only one refresh, no loop
    expect(rejections, 1);
    expect(server.seen, hasLength(2));
  });

  test('offline during the refresh keeps the user signed in', () async {
    refresh = () async => throw const SocketException('offline');
    server.answers.add(_rejected);

    await expectLater(client().getJson('/me'), throwsA(isA<ApiError>()));
    expect(rejections, 0);
  });

  test('requests refused at the same moment share one refresh', () async {
    server.answers.addAll([_rejected, _rejected, _ok, _ok]);
    refresh = () async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return currentToken = 'new-token';
    };
    final api = client();

    await Future.wait([api.getJson('/me'), api.getJson('/courses')]);

    expect(refreshes, 1);
    expect(rejections, 0);
  });

  test('a wrong password at sign-in (no token sent) is not refreshed',
      () async {
    server.answers.add((
      401,
      {'code': 'invalid_credentials', 'message': 'We could not sign you in.'}
    ));

    await expectLater(
      client(withToken: false).postJson('/auth/sign-in', body: {}),
      throwsA(isA<ApiError>()),
    );
    expect(refreshes, 0);
    expect(rejections, 0);
  });

  test('other errors are passed on untouched', () async {
    server.answers.addAll([
      (403, {'code': 'forbidden', 'message': 'No.'}),
      (500, {'code': 'internal_error', 'message': 'Oops.'}),
    ]);
    final api = client();

    await expectLater(api.getJson('/a'), throwsA(isA<ApiError>()));
    await expectLater(api.getJson('/b'), throwsA(isA<ApiError>()));
    expect(refreshes, 0);
    expect(rejections, 0);
  });
}
