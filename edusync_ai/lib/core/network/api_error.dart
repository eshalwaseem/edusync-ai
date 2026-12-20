import 'package:dio/dio.dart';

class ApiError implements Exception {
  const ApiError({
    required this.code,
    required this.message,
    this.statusCode,
    this.details,
    this.requestId,
  });

  factory ApiError.fromDio(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout ||
            DioExceptionType.sendTimeout ||
            DioExceptionType.receiveTimeout:
        return const ApiError(
          code: 'timeout',
          message: 'The server took too long to respond. Please try again.',
        );
      case DioExceptionType.connectionError:
        return const ApiError(
          code: 'network_error',
          message: "Can't reach the server. Check your connection and try again.",
        );
      default:
        break;
    }

    final response = e.response;
    final status = response?.statusCode;
    final data = response?.data;
    if (data is Map<String, dynamic>) {
      return ApiError(
        code: data['code']?.toString() ?? 'http_$status',
        message: data['message']?.toString() ?? _fallbackMessage(status),
        statusCode: status,
        details: data['details'],
        requestId: data['request_id']?.toString(),
      );
    }
    if (response != null) {
      return ApiError(
        code: 'http_$status',
        message: _fallbackMessage(status),
        statusCode: status,
      );
    }
    return const ApiError(
      code: 'unknown',
      message: 'Something went wrong. Please try again.',
    );
  }

  final String code;
  final String message;
  final int? statusCode;
  final Object? details;
  final String? requestId;

  bool get isUnauthenticated => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isNotFound => statusCode == 404;

  static String _fallbackMessage(int? status) => switch (status) {
        401 => 'Your session has ended. Please sign in again.',
        403 => 'You do not have permission to do that.',
        404 => 'We could not find what you were looking for.',
        _ => 'Something went wrong. Please try again.',
      };

  @override
  String toString() =>
      'ApiError($code, status: $statusCode, requestId: $requestId): $message';
}
