import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/bloc/auth_bloc.dart';
import '../../features/change_password/view/view.dart';
import '../../features/dashboard/view/view.dart';
import '../../features/forgot_password/view/view.dart';
import '../../features/login/view/view.dart';
import '../../features/profile/view/view.dart';
import '../../features/reset_password/view/view.dart';
import '../../features/splash/view/view.dart';
import 'not_found_page.dart';
import 'redirect.dart';
import 'routes.dart';

final _featureRoute = GoRoute(
  path: ':feature',
  builder: (context, state) =>
      FeaturePage(id: state.pathParameters['feature'] ?? ''),
);

class AppRouter {
  AppRouter(AuthBloc auth) : _refresh = _StreamListenable(auth.stream) {
    router = GoRouter(
      initialLocation: Routes.splash,
      refreshListenable: _refresh,
      redirect: (context, state) =>
          resolveRedirect(auth.state, state.matchedLocation),
      routes: [
        GoRoute(
          path: Routes.splash,
          builder: (context, state) => BlocBuilder<AuthBloc, AuthState>(
            bloc: auth,
            builder: (context, authState) => SplashPage(
              message: authState.profileError,
              onRetry: () => auth.add(const AuthProfileRetried()),
              onSignOut: () => auth.add(const AuthSignOutRequested()),
            ),
          ),
        ),
        GoRoute(
          path: Routes.login,
          builder: (context, state) => const LoginPage(),
        ),
        GoRoute(
          path: Routes.forgotPassword,
          builder: (context, state) => const ForgotPasswordPage(),
        ),
        GoRoute(
          path: Routes.changePassword,
          builder: (context, state) => const ChangePasswordPage(),
        ),
        GoRoute(
          path: Routes.resetPassword,
          builder: (context, state) => const ResetPasswordPage(),
        ),
        GoRoute(
          path: Routes.student,
          builder: (context, state) => const StudentHomePage(),
          routes: [_featureRoute],
        ),
        GoRoute(
          path: Routes.teacher,
          builder: (context, state) => const TeacherHomePage(),
          routes: [_featureRoute],
        ),
        GoRoute(
          path: Routes.admin,
          builder: (context, state) => const AdminHomePage(),
          routes: [_featureRoute],
        ),
        GoRoute(
          path: Routes.profile,
          builder: (context, state) => const ProfilePage(),
        ),
      ],
      errorBuilder: (context, state) => const NotFoundPage(),
    );
  }

  final _StreamListenable _refresh;
  late final GoRouter router;

  void dispose() {
    router.dispose();
    _refresh.dispose();
  }
}

class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<Object?> stream) {
    _subscription = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<Object?> _subscription;

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
