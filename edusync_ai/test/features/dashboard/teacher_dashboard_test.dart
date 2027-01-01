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

Map<String, dynamic> _teacher({
  List<Map<String, dynamic>> courses = const [],
  List<Map<String, dynamic>> materials = const [],
}) =>
    {
      'role': 'teacher',
      'university': {'code': 'DSU', 'name': 'DHA Suffa University'},
      'assigned_courses': courses,
      'recent_materials': materials,
    };

void main() {
  Future<void> open(
    WidgetTester tester,
    Future<Map<String, dynamic>> Function() fetch,
  ) async {
    final profile = ProfileCubit(FakeProfiles(json: meJson(role: 'teacher')).repository);
    final theme = ThemeCubit();
    addTearDown(profile.close);
    addTearDown(theme.close);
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
          child: const MaterialApp(home: TeacherHomePage()),
        ),
      ),
    );
  }

  test('student counts read naturally', () {
    expect(TeacherDashboardView.studentsLabel(0), '0 students');
    expect(TeacherDashboardView.studentsLabel(1), '1 student');
    expect(TeacherDashboardView.studentsLabel(42), '42 students');
  });

  testWidgets('shows a loading state first (NFR-026)', (tester) async {
    final answer = Completer<Map<String, dynamic>>();
    await open(tester, () => answer.future);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    answer.complete(_teacher());
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('an empty account shows an empty message per list (AC-DASH-1)',
      (tester) async {
    await open(tester, () async => _teacher());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('teacher_dashboard')), findsOneWidget);
    expect(find.byKey(const Key('teacher_courses_empty')), findsOneWidget);
    expect(find.byKey(const Key('teacher_uploads_empty')), findsOneWidget);
  });

  testWidgets('assigned courses with enrolled students and recent uploads (FR-053)',
      (tester) async {
    await open(
      tester,
      () async => _teacher(
        courses: [
          {
            'id': 'c1',
            'code': 'SE-301',
            'title': 'Software Design',
            'enrolled_students': 42,
          },
          {
            'id': 'c2',
            'code': 'SE-499',
            'title': 'Final Year Project',
            'enrolled_students': 1,
          },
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
    expect(find.text('42 students'), findsOneWidget);
    expect(find.text('1 student'), findsOneWidget);
    expect(find.text('Week 1 slides'), findsOneWidget);
    expect(find.byKey(const Key('teacher_courses_empty')), findsNothing);
    expect(find.byKey(const Key('teacher_uploads_empty')), findsNothing);
  });

  testWidgets('teachers get no AI assistant shortcut', (tester) async {
    await open(tester, () async => _teacher());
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
      return _teacher();
    });
    await tester.pumpAndSettle();

    expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.byKey(const Key('teacher_dashboard')), findsOneWidget);
  });

  testWidgets('the teacher home has the design layout and bottom bar',
      (tester) async {
    await open(tester, () async => _teacher());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home_header')), findsOneWidget);
    expect(find.byKey(const Key('teacher_hero')), findsOneWidget);
    expect(find.text('Upload material'), findsOneWidget);
    expect(find.text('Mark attendance'), findsOneWidget);
    for (final tab in ['Home', 'Courses', 'Attendance', 'Profile']) {
      expect(find.text(tab), findsOneWidget, reason: tab);
    }
    expect(find.text('AI Chat'), findsNothing);
  });
}
