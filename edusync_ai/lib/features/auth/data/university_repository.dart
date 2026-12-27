import 'package:equatable/equatable.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error.dart';

class UniversitySummary extends Equatable {
  const UniversitySummary({required this.code, required this.name});

  factory UniversitySummary.fromJson(Map<String, dynamic> json) =>
      UniversitySummary(
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '',
      );

  final String code;
  final String name;

  @override
  List<Object?> get props => [code, name];
}

typedef UniversityLookupCall = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> query,
);


class UniversityRepository {
  UniversityRepository({required this._lookup});

  factory UniversityRepository.fromApi(ApiClient api) => UniversityRepository(
        lookup: (query) => api.getJson('universities/lookup', query: query),
      );

  final UniversityLookupCall _lookup;

  Future<UniversitySummary?> findByCode(String code) =>
      _find({'code': code.trim().toUpperCase()});

  Future<UniversitySummary?> findByEmail(String email) =>
      _find({'email': email.trim()});

  Future<UniversitySummary?> _find(Map<String, dynamic> query) async {
    try {
      final summary = UniversitySummary.fromJson(await _lookup(query));
      return summary.code.isEmpty ? null : summary;
    } on ApiError catch (error) {
      // Unknown and suspended universities both answer 404 (not_found).
      if (error.statusCode == 404 || error.code == 'not_found') return null;
      rethrow;
    }
  }
}
