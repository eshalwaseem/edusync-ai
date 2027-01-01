import 'package:edusync_ai/features/auth/bloc/auth_bloc.dart';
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

  testWidgets('a student sees student menu items only (AC-RBAC-5)',
      (tester) async {
    await show(
      tester,
      const Scaffold(drawer: RoleDrawer(), body: SizedBox()),
      me: meJson(),
    );
    final scaffold = tester.firstState<ScaffoldState>(find.byType(Scaffold));
    scaffold.openDrawer();
    await tester.pumpAndSettle();

    expect(find.text('AI Course Assistant'), findsOneWidget);
    expect(find.text('My courses'), findsOneWidget);
    expect(find.text('Users and roles'), findsNothing);
    expect(find.text('Mark attendance'), findsNothing);
  });

  testWidgets('an administrator sees administrator menu items only',
      (tester) async {
    await show(
      tester,
      const Scaffold(drawer: RoleDrawer(), body: SizedBox()),
      me: meJson(role: 'university_admin'),
    );
    tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();

    expect(find.text('Users and roles'), findsOneWidget);
    expect(find.text('AI Course Assistant'), findsNothing);
  });

  testWidgets('a society president also sees society events', (tester) async {
    await show(
      tester,
      const Scaffold(drawer: RoleDrawer(), body: SizedBox()),
      me: {
        ...meJson(),
        'responsibilities': {
          'societies': [
            {'id': 's1', 'name': 'Coding Society', 'role': 'president'},
          ],
        },
      },
    );
    tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();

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
