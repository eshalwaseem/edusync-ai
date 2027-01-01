import 'dart:async';

import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/core/theme/cubit/theme_cubit.dart';
import 'package:edusync_ai/features/dashboard/data/dashboard_repository.dart';
import 'package:edusync_ai/features/dashboard/view/view.dart';
import 'package:edusync_ai/features/dashboard/widgets/widgets.dart';
import 'package:edusync_ai/features/profile/cubit/profile_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fakes.dart';

Map<String, dynamic> _admin({
  int students = 0,
  int teachers = 0,
  int courses = 0,
  List<Map<String, dynamic>> faculties = const [],
}) =>
    {
      'role': 'university_admin',
      'university': {'code': 'DSU', 'name': 'DHA Suffa University'},
      'totals': {'students': students, 'teachers': teachers, 'courses': courses},
      'faculties': faculties,
    };

void main() {
  Future<void> open(
    WidgetTester tester,
    Future<Map<String, dynamic>> Function() fetch,
  ) async {
    final profile = ProfileCubit(
      FakeProfiles(json: meJson(role: 'university_admin')).repository,
    );
    final theme = ThemeCubit();
    addTearDown(profile.close);
    addTearDown(theme.close);
    await profile.load();
    // A tall screen, so the whole dashboard is built.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepositoryProvider.value(
        value: DashboardRepository(fetch: fetch),
        child: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: profile),
            BlocProvider.value(value: theme),
          ],
          child: const MaterialApp(home: AdminHomePage()),
        ),
      ),
    );
  }

  test('large totals get thousands separators', () {
    expect(formatCount(0), '0');
    expect(formatCount(94), '94');
    expect(formatCount(1840), '1,840');
    expect(formatCount(1234567), '1,234,567');
  });

  testWidgets('shows a loading state first (NFR-026)', (tester) async {
    final answer = Completer<Map<String, dynamic>>();
    await open(tester, () => answer.future);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    answer.complete(_admin());
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('totals, university and an empty faculties list (FR-055)',
      (tester) async {
    await open(tester, () async => _admin(students: 1840, teachers: 94));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('admin_dashboard')), findsOneWidget);
    expect(find.text('DHA Suffa University'), findsOneWidget);
    expect(find.text('1,840'), findsOneWidget);
    expect(find.text('94'), findsOneWidget);
    expect(find.byKey(const Key('admin_faculties_empty')), findsOneWidget);
  });

  testWidgets('faculties are listed with their departments', (tester) async {
    await open(
      tester,
      () async => _admin(
        faculties: [
          {
            'name': 'Faculty of Computing',
            'departments': [
              {'name': 'Software Engineering'},
              {'name': 'Computer Science'},
            ],
          },
          {'name': 'Faculty of Management', 'departments': <Object>[]},
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Faculty of Computing'), findsOneWidget);
    expect(find.text('Software Engineering • Computer Science'), findsOneWidget);
    expect(find.text('No departments yet'), findsOneWidget);
    expect(find.byKey(const Key('admin_faculties_empty')), findsNothing);
  });

  testWidgets('the admin home has the design layout and bottom bar',
      (tester) async {
    await open(tester, () async => _admin());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home_header')), findsOneWidget);
    expect(find.text('Isolated'), findsOneWidget);
    expect(find.text('Add user'), findsOneWidget);
    expect(find.text('CSV import'), findsOneWidget);
    for (final tab in ['Overview', 'Users', 'Structure', 'Profile']) {
      expect(find.text(tab), findsOneWidget, reason: tab);
    }
    expect(find.text('AI Chat'), findsNothing);
  });

  testWidgets('a server error shows an error state with retry', (tester) async {
    var calls = 0;
    await open(tester, () async {
      if (calls++ == 0) {
        throw const ApiError(
          code: 'internal_error',
          message: 'Something went wrong. Please try again.',
          statusCode: 500,
        );
      }
      return _admin();
    });
    await tester.pumpAndSettle();

    expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.byKey(const Key('admin_dashboard')), findsOneWidget);
  });
}
