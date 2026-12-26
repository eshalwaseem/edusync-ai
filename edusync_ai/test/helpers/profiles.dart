import 'package:edusync_ai/features/profile/data/profile_repository.dart';

Map<String, dynamic> meJson({
  String role = 'student',
  bool mustChangePassword = false,
  String fullName = 'Hafsa Hanif',
}) =>
    {
      'id': '00000000-0000-0000-0000-000000000001',
      'email': 'se231028@dsu.edu.pk',
      'full_name': fullName,
      'role': role,
      'status': 'active',
      'must_change_password': mustChangePassword,
      'university': {'id': 'u1', 'code': 'DSU', 'name': 'DHA Suffa University'},
      'responsibilities': {'department_head_of': <Object>[]},
    };

ProfileRepository fakeProfiles({Map<String, dynamic>? json, Object? error}) =>
    ProfileRepository(
      load: (_) async {
        if (error != null) throw error;
        return json ?? meJson();
      },
    );
