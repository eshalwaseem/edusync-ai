import 'package:edusync_ai/core/navigation/role_navigation.dart';
import 'package:edusync_ai/features/auth/bloc/auth_bloc.dart';
import 'package:edusync_ai/features/auth/models/user_role.dart';
import 'package:edusync_ai/features/dashboard/view/view.dart';
import 'package:edusync_ai/features/dashboard/widgets/widgets.dart';
import 'package:edusync_ai/features/profile/cubit/profile_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_auth_gateway.dart';
import '../../helpers/fakes.dart';

const _teacher = {'courses', 'materials', 'attendance', 'events'};
const _student = {'courses', 'materials', 'assistant', 'records', 'events'};

/// The exact menu (bottom bar tabs and More items) of every kind of user, from the answer of GET /me
/// (RBAC-T1, AC-RBAC-5). The same users as the backend's access matrix test.
final _users = <String, (String, Map<String, dynamic>, Set<String>)>{
  'administrator': (
    'university_admin',
    {},
    {
      'structure', 'users', 'responsibilities', 'courses-admin', 'reports',
      'sign-in-settings', 'events',
    },
  ),
  'teacher': ('teacher', {}, _teacher),
  'student': ('student', {}, _student),
  'department head': (
    'teacher',
    {
      'department_head_of': [
        {'id': 'd1', 'code': 'SE', 'name': 'Software Engineering'},
      ],
    },
    {..._teacher, 'department-events'},
  ),
  'events supervisor': (
    'teacher',
    {'events_supervisor': true},
    {..._teacher, 'event-review'},
  ),
  for (final role in ['president', 'organizer'])
    'society $role': (
      'student',
      {
        'societies': [
          {'id': 's1', 'name': 'Coding Society', 'role': role},
        ],
      },
      {..._student, 'society-events'},
    ),
  for (final (role, menu) in [('student', _student), ('teacher', _teacher)])
    '$role event staff': (
      role,
      {
        'event_staff_for': [
          {'id': 'e1', 'title': 'Tech Week'},
        ],
      },
      {...menu, 'check-in'},
    ),
};

void main() {
  Future<void> show(WidgetTester tester, Widget child, String user) async {
    // Tall enough for the whole menu: a list builds only what is on screen.
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final (role, responsibilities, _) = _users[user]!;
    final profiles = FakeProfiles(
      json: {...meJson(role: role), 'responsibilities': responsibilities},
    );
    final gateway = FakeAuthGateway(hasSession: true);
    final auth = AuthBloc(
      gateway: gateway,
      profiles: profiles.repository,
      universities: FakeUniversities().repository,
    );
    final profile = ProfileCubit(profiles.repository);
    addTearDown(auth.close);
    addTearDown(profile.close);
    addTearDown(gateway.dispose);
    await profile.load();

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: auth),
          BlocProvider.value(value: profile),
        ],
        child: MaterialApp(home: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final user in _users.keys) {
    final menu = _users[user]!.$3;

    testWidgets('$user: the bottom bar and More show exactly the items of the role',
        (tester) async {
      final role = UserRole.fromApi(_users[user]!.$1)!;
      await show(
        tester,
        Scaffold(
          body: ListView(children: [RoleMoreSection(role: role)]),
          bottomNavigationBar: RoleBottomBar(role: role, current: homeTabId),
        ),
        user,
      );

      bool onScreen(String id) =>
          find.byKey(Key('nav_$id')).evaluate().isNotEmpty ||
          find.byKey(Key('tab_$id')).evaluate().isNotEmpty;
      final shown = {
        for (final item in navItems)
          if (onScreen(item.id)) item.id,
      };
      expect(shown, menu);
    });

    testWidgets('$user: no hidden item opens by its address', (tester) async {
      for (final item in navItems) {
        await show(tester, FeaturePage(key: UniqueKey(), id: item.id), user);
        expect(
          find.text('We could not find that page.'),
          menu.contains(item.id) ? findsNothing : findsOneWidget,
          reason: item.id,
        );
      }
    });
  }
}
