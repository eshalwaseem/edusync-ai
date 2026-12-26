import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/features/auth/data/university_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UniversityRepository', () {
    test('sends the code in upper case and returns the university', () async {
      Map<String, dynamic>? sent;
      final repository = UniversityRepository(
        lookup: (query) async {
          sent = query;
          return {'code': 'DSU', 'name': 'DHA Suffa University'};
        },
      );

      final university = await repository.findByCode(' dsu ');

      expect(sent, {'code': 'DSU'});
      expect(
        university,
        const UniversitySummary(code: 'DSU', name: 'DHA Suffa University'),
      );
    });

    test('a 404 (unknown or suspended university) gives null', () async {
      final repository = UniversityRepository(
        lookup: (_) async => throw const ApiError(
          code: 'not_found',
          message: 'Not found.',
          statusCode: 404,
        ),
      );

      expect(await repository.findByEmail('a@gmail.com'), isNull);
    });

    test('other errors are passed on', () async {
      const offline = ApiError(code: 'network_error', message: 'Offline.');
      final repository = UniversityRepository(
        lookup: (_) async => throw offline,
      );

      await expectLater(repository.findByCode('DSU'), throwsA(offline));
    });
  });
}
