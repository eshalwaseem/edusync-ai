import '../../features/auth/bloc/auth_bloc.dart';
import 'routes.dart';


String? resolveRedirect(AuthState auth, String location) {
  final atSplash = location == Routes.splash;
  final atPublic = Routes.publicRoutes.contains(location);
  final atChangePassword = location == Routes.changePassword;

  switch (auth.status) {
    case AuthStatus.resettingPassword:
      return location == Routes.resetPassword ? null : Routes.resetPassword;

    case AuthStatus.unknown:
      return atSplash ? null : Routes.splash;

    case AuthStatus.unauthenticated:
      return atPublic ? null : Routes.login;

    case AuthStatus.authenticated:
      final role = auth.role;
      if (role == null) return atSplash ? null : Routes.splash;

      if (auth.mustChangePassword) {
        return atChangePassword ? null : Routes.changePassword;
      }

      final home = Routes.homeFor(role);
      if (atSplash || atPublic || atChangePassword) return home;
      if (!Routes.isAllowedFor(role, location)) return home;
      return null;
  }
}
