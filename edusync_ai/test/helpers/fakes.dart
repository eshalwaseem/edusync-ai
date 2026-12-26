import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/features/auth/data/university_repository.dart';
import 'package:edusync_ai/features/profile/data/profile_repository.dart';

import 'profiles.dart';

export 'profiles.dart' show meJson;

class FakeProfiles {
  FakeProfiles({this.json, this.error});

  Map<String, dynamic>? json;
  Object? error;
  final requestedCodes = <String?>[];

  late final repository = ProfileRepository(
    load: (universityCode) async {
      requestedCodes.add(universityCode);
      final failure = error;
      if (failure != null) throw failure;
      return json ?? meJson();
    },
  );
}

class FakeUniversities {
  FakeUniversities({
    this.byDomain = const {'dsu.edu.pk': 'DSU', 'etu.edusync.test': 'ETU'},
    this.error,
  });

  final Map<String, String> byDomain;
  Object? error;
  final queries = <Map<String, dynamic>>[];

  late final repository = UniversityRepository(
    lookup: (query) async {
      queries.add(query);
      final failure = error;
      if (failure != null) throw failure;
      final email = query['email'] as String?;
      final code = email != null
          ? byDomain[email.split('@').last.toLowerCase()]
          : query['code'] as String?;
      if (code == null || !byDomain.containsValue(code)) {
        throw const ApiError(
          code: 'not_found',
          message: 'We could not find what you were looking for.',
          statusCode: 404,
        );
      }
      return {'code': code, 'name': 'University $code'};
    },
  );
}
