import 'dart:async';

import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/core/theme/cubit/theme_cubit.dart';
import 'package:edusync_ai/features/dashboard/data/dashboard_repository.dart';
import 'package:edusync_ai/features/dashboard/view/view.dart';
import 'package:edusync_ai/features/profile/cubit/profile_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fakes.dart';

Map<String, dynamic> _student({
  List<Map<String, dynamic>> courses = const [],
  List<Map<String, dynamic>> materials = const [],
  bool assistant = true,
}) =>
    {
      'role': 'student',
      'university': {'code': 'DSU', 'name': 'DHA Suffa University'},
      'enrolled_courses': courses,
      'recent_materials': materials,
      'ai_assistant_available': assistant,
    };

void main() {
  Future<void> open(
    WidgetTester tester,
    Future<Map<String, dynamic>> Function() fetch,
  ) async {
    final profiles = FakeProfiles();
    final profile = ProfileCubit(profiles.repository);
    final theme = ThemeCubit();
    addTearDown(profile.close);
    addTearDown(theme.close);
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
            BlocProvider.value(value: theme), // the theme button in the header
          ],
          child: const MaterialApp(home: StudentHomePage()),
        ),
      ),
    );
  }

  testWidgets('shows a loading state first (NFR-026)', (tester) async {
    final answer = Completer<Map<String, dynamic>>();
    await open(tester, () => answer.future);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    answer.complete(_student());
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('an empty account: assistant shortcut and empty lists (AC-DASH-1)',
      (tester) async {
    await open(tester, () async => _student());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('student_assistant_shortcut')), findsOneWidget);
    expect(find.text('AI Course Assistant'), findsOneWidget);
    expect(find.byKey(const Key('student_courses_empty')), findsOneWidget);
    expect(find.byKey(const Key('student_materials_empty')), findsOneWidget);
  });

  testWidgets('enrolled courses and recent materials are listed (FR-051)',
      (tester) async {
    await open(
      tester,
      () async => _student(
        courses: [
          {'id': 'c1', 'code': 'SE-301', 'title': 'Software Design'},
        ],
        materials: [
          {
            'id': 'm1',
            'title': 'Week 1 slides',
            'course_code': 'SE-301',
            'uploaded_at': '2027-01-01T09:00:00Z',
          },
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Software Design'), findsOneWidget);
    expect(find.text('Week 1 slides'), findsOneWidget);
    expect(find.byKey(const Key('student_courses_empty')), findsNothing);
    expect(find.byKey(const Key('student_materials_empty')), findsNothing);
  });

  testWidgets('no shortcut when the assistant is not available',
      (tester) async {
    await open(tester, () async => _student(assistant: false));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('student_assistant_shortcut')), findsNothing);
  });

  testWidgets('a server error shows an error state with retry (AC-DASH-1)',
      (tester) async {
    var calls = 0;
    await open(tester, () async {
      if (calls++ == 0) {
        throw const ApiError(
          code: 'internal_error',
          message: 'Something went wrong. Please try again.',
          statusCode: 500,
        );
      }
      return _student();
    });
    await tester.pumpAndSettle();

    expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.byKey(const Key('student_dashboard')), findsOneWidget);
  });

  testWidgets('the student home has the design layout and bottom bar',
      (tester) async {
    await open(
      tester,
      () async => _student(
        courses: [
          {'id': 'c1', 'code': 'SE-301', 'title': 'Software Design'},
          {'id': 'c2', 'code': 'CS-402', 'title': 'Cloud Architecture'},
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home_header')), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('2 active'), findsOneWidget);
    expect(find.text('Ask AI Assistant'), findsOneWidget);
    expect(find.byKey(const Key('role_bottom_bar')), findsOneWidget);
    for (final tab in ['Home', 'Courses', 'AI Chat', 'Profile']) {
      expect(find.text(tab), findsOneWidget, reason: tab);
    }
    expect(find.byKey(const Key('home_more')), findsOneWidget);
    expect(find.byKey(const Key('nav_materials')), findsOneWidget);
  });
}
