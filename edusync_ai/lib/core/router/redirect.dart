import '../../features/auth/bloc/auth_bloc.dart';
import 'routes.dart';


String? resolveRedirect(AuthState auth, String location) {
  final atSplash = location == Routes.splash;
  final atPublic = Routes.publicRoutes.contains(location);
  final atChangePassword = location == Routes.changePassword;

  switch (auth.status) {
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

/// Simple login/home redirect used by the S1-07 auth skeleton tests.
String? appRedirect({
  required bool isLoggedIn,
  required String currentLocation,
}) {
  const loginRoute = '/login';
  const homeRoute = '/home';

  if (!isLoggedIn && currentLocation != loginRoute) {
    return loginRoute;
  }

  if (isLoggedIn && currentLocation == loginRoute) {
    return homeRoute;
  }

  return null;
}
