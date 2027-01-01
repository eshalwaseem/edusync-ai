import 'package:dio/dio.dart';

import 'api_error.dart';

class ApiClient {
  ApiClient({
    required String baseUrl,
    required Future<String?> Function() tokenProvider,
    String? deviceId,
    Dio? dio,
    Future<String?> Function()? refreshToken,
    Future<void> Function()? onSessionRejected,
    Future<void> Function()? onAccessDenied,
    void Function()? onForbidden,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: baseUrl,
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 30),
                headers: {'Accept': 'application/json'},
              ),
            ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token =
              options.extra[_retried] == true ? null : await tokenProvider();
          if (token != null) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          if (deviceId != null) options.headers['X-Device-Id'] = deviceId;
          handler.next(options);
        },
        onError: (error, handler) async {

          switch (_refusal(error)) {
            case 'access_denied':
              await onAccessDenied?.call();
            case 'forbidden':
              onForbidden?.call();
          }
          if (refreshToken == null || !_tokenRejected(error)) {
            handler.next(error);
            return;
          }

          final String? fresh;
          try {
            fresh = await _refreshOnce(refreshToken);
          } on Object {
            handler.next(error);
            return;
          }
          if (fresh == null) {
            await onSessionRejected?.call();
            handler.next(error);
            return;
          }
          final options = error.requestOptions
            ..extra[_retried] = true
            ..headers['Authorization'] = 'Bearer $fresh';
          try {
            handler.resolve(await _dio.fetch<dynamic>(options));
            return;
          } on DioException catch (retryError) {
            if (retryError.response?.statusCode == 401) {
              await onSessionRejected?.call();
            }
            handler.next(retryError);
            return;
          }
        },
      ),
    );
  }

  final Dio _dio;

  static const _retried = 'edusync.retried_after_refresh';

  Future<String?>? _refreshing;

  Future<String?> _refreshOnce(Future<String?> Function() refresh) =>
      _refreshing ??= refresh().whenComplete(() => _refreshing = null);

  static String? _refusal(DioException error) {
    if (error.response?.statusCode != 403 ||
        !error.requestOptions.headers.containsKey('Authorization')) {
      return null;
    }
    final data = error.response?.data;
    return data is Map ? data['code']?.toString() : null;
  }

  static bool _tokenRejected(DioException error) =>
      error.response?.statusCode == 401 &&
      error.requestOptions.headers.containsKey('Authorization') &&
      error.requestOptions.extra[_retried] != true;

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? query,
  }) =>
      _send(() => _dio.get<Map<String, dynamic>>(path, queryParameters: query));

  Future<Map<String, dynamic>> postJson(String path, {Object? body}) =>
      _send(() => _dio.post<Map<String, dynamic>>(path, data: body));

  Future<Map<String, dynamic>> patchJson(String path, {Object? body}) =>
      _send(() => _dio.patch<Map<String, dynamic>>(path, data: body));

  Future<void> delete(String path) =>
      _send(() => _dio.delete<Map<String, dynamic>>(path));

  Future<Map<String, dynamic>> _send(
    Future<Response<Map<String, dynamic>>> Function() request,
  ) async {
    try {
      final response = await request();
      return response.data ?? <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiError.fromDio(e);
    }
  }
}
