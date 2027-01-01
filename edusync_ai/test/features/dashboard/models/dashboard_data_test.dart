import 'package:edusync_ai/features/dashboard/data/dashboard_repository.dart';
import 'package:edusync_ai/features/dashboard/models/dashboard_data.dart';
import 'package:flutter_test/flutter_test.dart';

const _university = {'code': 'DSU', 'name': 'DHA Suffa University'};

void main() {
  test('reads the student dashboard (FR-051)', () {
    final data = DashboardData.fromJson({
      'role': 'student',
      'university': _university,
      'enrolled_courses': [
        {'id': 'c1', 'code': 'SE-301', 'title': 'Software Design'},
      ],
      'recent_materials': [
        {
          'id': 'm1',
          'title': 'Week 1 slides',
          'course_code': 'SE-301',
          'uploaded_at': '2027-01-01T09:00:00Z',
        },
      ],
      'ai_assistant_available': true,
    });

    expect(data, isA<StudentDashboardData>());
    final student = data as StudentDashboardData;
    expect(student.universityName, 'DHA Suffa University');
    expect(student.enrolledCourses.single.code, 'SE-301');
    expect(student.recentMaterials.single.uploadedAt, DateTime.utc(2027, 1, 1, 9));
    expect(student.aiAssistantAvailable, isTrue);
  });

  test('reads an empty student dashboard (today, until Sprint 3)', () {
    final data = DashboardData.fromJson({
      'role': 'student',
      'university': _university,
      'enrolled_courses': <Object>[],
      'recent_materials': <Object>[],
      'ai_assistant_available': true,
    }) as StudentDashboardData;
    expect(data.enrolledCourses, isEmpty);
    expect(data.recentMaterials, isEmpty);
  });

  test('reads the teacher and administrator dashboards (for DASH-03, DASH-04)', () {
    final teacher = DashboardData.fromJson({
      'role': 'teacher',
      'university': _university,
      'assigned_courses': [
        {'id': 'c1', 'code': 'SE-301', 'title': 'Software Design', 'enrolled_students': 42},
      ],
      'recent_materials': <Object>[],
    }) as TeacherDashboardData;
    expect(teacher.assignedCourses.single.enrolledStudents, 42);

    final admin = DashboardData.fromJson({
      'role': 'university_admin',
      'university': _university,
      'totals': {'students': 120, 'teachers': 14, 'courses': 0},
      'faculties': <Object>[],
    }) as AdminDashboardData;
    expect((admin.students, admin.teachers, admin.courses), (120, 14, 0));
  });

  test('an unknown role is refused', () {
    expect(
      () => DashboardData.fromJson({'role': 'hacker'}),
      throwsFormatException,
    );
  });

  test('the repository loads GET /dashboard', () async {
    var calls = 0;
    final repository = DashboardRepository(
      fetch: () async {
        calls++;
        return {
          'role': 'student',
          'university': _university,
          'ai_assistant_available': true,
        };
      },
    );
    expect(await repository.load(), isA<StudentDashboardData>());
    expect(calls, 1);
  });
}
