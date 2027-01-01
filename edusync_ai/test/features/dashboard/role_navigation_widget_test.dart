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

void main() {
  Future<void> show(
    WidgetTester tester,
    Widget child, {
    required Map<String, dynamic> me,
  }) async {
    final profiles = FakeProfiles(json: me);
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

  Widget home(UserRole role) => Scaffold(
        body: ListView(children: [RoleMoreSection(role: role)]),
        bottomNavigationBar: RoleBottomBar(role: role, current: homeTabId),
      );

  testWidgets('a student sees student tabs and items only (AC-RBAC-5)',
      (tester) async {
    await show(tester, home(UserRole.student), me: meJson());

    expect(find.text('AI Chat'), findsOneWidget);
    expect(find.text('Courses'), findsOneWidget);
    expect(find.text('Course materials'), findsOneWidget);
    expect(find.text('Users'), findsNothing);
    expect(find.text('Users and roles'), findsNothing);
    expect(find.text('Attendance'), findsNothing);
    expect(find.text('Mark attendance'), findsNothing);
  });

  testWidgets('a teacher sees teacher tabs and items only', (tester) async {
    await show(tester, home(UserRole.teacher), me: meJson(role: 'teacher'));

    expect(find.text('Attendance'), findsOneWidget);
    expect(find.text('AI Chat'), findsNothing);
    expect(find.text('Users'), findsNothing);
  });

  testWidgets('an administrator sees administrator tabs and items only',
      (tester) async {
    await show(
      tester,
      home(UserRole.universityAdmin),
      me: meJson(role: 'university_admin'),
    );

    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Users'), findsOneWidget);
    expect(find.text('Structure'), findsOneWidget);
    expect(find.text('Reports'), findsOneWidget);
    expect(find.text('AI Chat'), findsNothing);
    expect(find.text('Course materials'), findsNothing);
  });

  testWidgets('a society president also sees society events', (tester) async {
    await show(
      tester,
      home(UserRole.student),
      me: {
        ...meJson(),
        'responsibilities': {
          'societies': [
            {'id': 's1', 'name': 'Coding Society', 'role': 'president'},
          ],
        },
      },
    );

    expect(find.text('Society events'), findsOneWidget);
  });

  testWidgets('an item of the role says when it arrives', (tester) async {
    await show(tester, const FeaturePage(id: 'courses'), me: meJson());
    expect(find.text('Coming in Sprint 3'), findsOneWidget);
  });

  testWidgets('a hidden item typed in directly is not found (FR-050)',
      (tester) async {
    await show(tester, const FeaturePage(id: 'users'), me: meJson());
    expect(find.text('We could not find that page.'), findsOneWidget);
    expect(find.text('Users and roles'), findsNothing);
  });
}
