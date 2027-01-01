import 'package:equatable/equatable.dart';

sealed class DashboardData extends Equatable {
  const DashboardData({required this.universityName});

  factory DashboardData.fromJson(Map<String, dynamic> json) {
    final university = json['university'];
    final name = university is Map ? university['name'] as String? ?? '' : '';
    return switch (json['role']) {
      'student' => StudentDashboardData(
          universityName: name,
          enrolledCourses: _list(json['enrolled_courses'], CourseSummary.fromJson),
          recentMaterials: _list(json['recent_materials'], MaterialSummary.fromJson),
          aiAssistantAvailable: json['ai_assistant_available'] == true,
        ),
      'teacher' => TeacherDashboardData(
          universityName: name,
          assignedCourses: _list(json['assigned_courses'], CourseSummary.fromJson),
          recentMaterials: _list(json['recent_materials'], MaterialSummary.fromJson),
        ),
      'university_admin' => AdminDashboardData(
          universityName: name,
          students: _int(json['totals'], 'students'),
          teachers: _int(json['totals'], 'teachers'),
          courses: _int(json['totals'], 'courses'),
          faculties: _list(json['faculties'], FacultySummary.fromJson),
        ),
      _ => throw const FormatException('Unknown dashboard role.'),
    };
  }

  final String universityName;
}

final class StudentDashboardData extends DashboardData {
  const StudentDashboardData({
    required super.universityName,
    this.enrolledCourses = const [],
    this.recentMaterials = const [],
    this.aiAssistantAvailable = false,
  });

  final List<CourseSummary> enrolledCourses;
  final List<MaterialSummary> recentMaterials;
  final bool aiAssistantAvailable;

  @override
  List<Object?> get props =>
      [universityName, enrolledCourses, recentMaterials, aiAssistantAvailable];
}

final class TeacherDashboardData extends DashboardData {
  const TeacherDashboardData({
    required super.universityName,
    this.assignedCourses = const [],
    this.recentMaterials = const [],
  });

  final List<CourseSummary> assignedCourses;
  final List<MaterialSummary> recentMaterials;

  @override
  List<Object?> get props => [universityName, assignedCourses, recentMaterials];
}

final class AdminDashboardData extends DashboardData {
  const AdminDashboardData({
    required super.universityName,
    this.students = 0,
    this.teachers = 0,
    this.courses = 0,
    this.faculties = const [],
  });

  final int students;
  final int teachers;
  final int courses;
  final List<FacultySummary> faculties;

  @override
  List<Object?> get props =>
      [universityName, students, teachers, courses, faculties];
}

class CourseSummary extends Equatable {
  const CourseSummary({
    required this.id,
    required this.code,
    required this.title,
    this.enrolledStudents,
  });

  factory CourseSummary.fromJson(Map<String, dynamic> json) => CourseSummary(
        id: json['id'] as String? ?? '',
        code: json['code'] as String? ?? '',
        title: json['title'] as String? ?? '',
        enrolledStudents: (json['enrolled_students'] as num?)?.toInt(),
      );

  final String id;
  final String code;
  final String title;

  final int? enrolledStudents;

  @override
  List<Object?> get props => [id, code, title, enrolledStudents];
}

class MaterialSummary extends Equatable {
  const MaterialSummary({
    required this.id,
    required this.title,
    required this.courseCode,
    this.uploadedAt,
  });

  factory MaterialSummary.fromJson(Map<String, dynamic> json) => MaterialSummary(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        courseCode: json['course_code'] as String? ?? '',
        uploadedAt: DateTime.tryParse(json['uploaded_at'] as String? ?? ''),
      );

  final String id;
  final String title;
  final String courseCode;
  final DateTime? uploadedAt;

  @override
  List<Object?> get props => [id, title, courseCode, uploadedAt];
}

class FacultySummary extends Equatable {
  const FacultySummary({required this.name, this.departments = const []});

  factory FacultySummary.fromJson(Map<String, dynamic> json) => FacultySummary(
        name: json['name'] as String? ?? '',
        departments: [
          for (final d in json['departments'] as List? ?? const [])
            if (d is Map<String, dynamic>) d['name'] as String? ?? '',
        ],
      );

  final String name;
  final List<String> departments;

  @override
  List<Object?> get props => [name, departments];
}

List<T> _list<T>(Object? value, T Function(Map<String, dynamic>) parse) => [
      for (final item in value as List? ?? const [])
        if (item is Map<String, dynamic>) parse(item),
    ];

int _int(Object? map, String key) =>
    map is Map ? (map[key] as num?)?.toInt() ?? 0 : 0;
