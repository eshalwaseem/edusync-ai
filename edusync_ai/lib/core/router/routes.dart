import '../../features/auth/models/user_role.dart';

abstract final class Routes {
  static const splash = '/splash';
  static const login = '/login';
  static const forgotPassword = '/forgot-password';
  static const changePassword = '/change-password';
  static const resetPassword = '/reset-password';

  static const student = '/student';
  static const teacher = '/teacher';
  static const admin = '/admin';

  static const profile = '/profile';

  static const publicRoutes = {login, forgotPassword};

  static String homeFor(UserRole role) => switch (role) {
        UserRole.student => student,
        UserRole.teacher => teacher,
        UserRole.universityAdmin => admin,
      };

  static bool isAllowedFor(UserRole role, String location) {
    final home = homeFor(role);
    return location == home ||
        location.startsWith('$home/') ||
        location == profile;
  }
}
