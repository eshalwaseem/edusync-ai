
enum UserRole {
  student,
  teacher,
  universityAdmin;


  static UserRole? fromApi(String? value) => switch (value) {
        'student' => UserRole.student,
        'teacher' => UserRole.teacher,
        'university_admin' => UserRole.universityAdmin,
        _ => null,
      };
}
