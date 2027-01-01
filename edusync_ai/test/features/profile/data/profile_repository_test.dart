import 'package:edusync_ai/features/profile/data/profile_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes.dart';

void main() {
  group('ProfileRepository', () {
    test('passes the university code to /me and caches the profile', () async {
      final codes = <String?>[];
      final repository = ProfileRepository(
        load: (code) async {
          codes.add(code);
          return meJson();
        },
      );

      final profile = await repository.fetchMe(universityCode: 'DSU');
      final again = await repository.fetchMe();

      expect(codes, ['DSU']);
      expect(again, profile);
      expect(repository.cached?.role, 'student');
    });

    test('a university check always asks the backend again', () async {
      var calls = 0;
      final repository = ProfileRepository(
        load: (_) async {
          calls++;
          return meJson();
        },
      );

      await repository.fetchMe();
      await repository.fetchMe(universityCode: 'DSU');

      expect(calls, 2);
    });

    test('clear forgets the profile (FR-010)', () async {
      final repository = ProfileRepository(load: (_) async => meJson());
      await repository.fetchMe();

      repository.clear();

      expect(repository.cached, isNull);
    });
  });

  test('reads the responsibilities from /me (RBAC-07)', () async {
    final repository = ProfileRepository(
      load: (_) async => {
        ...meJson(role: 'teacher'),
        'responsibilities': {
          'department_head_of': [
            {'id': 'd1', 'code': 'SE', 'name': 'Software Engineering'},
          ],
          'events_supervisor': true,
          'societies': <Object>[],
          'event_staff_for': [
            {'id': 'e1', 'title': 'Tech Week'},
          ],
        },
      },
    );
    final held = (await repository.fetchMe()).responsibilities;
    expect(held.departmentHeadOf, ['Software Engineering']);
    expect(held.eventsSupervisor, isTrue);
    expect(held.isEventStaff, isTrue);
    expect(held.leadsASociety, isFalse);
  });
}
