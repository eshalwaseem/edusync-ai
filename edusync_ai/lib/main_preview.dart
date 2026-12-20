// UI preview: shows the login, forgot password and splash screens without
// Supabase, the backend or an env file.
//
//   flutter run -t lib/main_preview.dart
//
// Sign-in always "fails" here, so you also see the error message.
// For the real app keep using main.dart.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'core/router/routes.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/bloc/auth_bloc.dart';
import 'features/auth/data/auth_gateway.dart';
import 'features/forgot_password/view/view.dart';
import 'features/login/view/view.dart';
import 'features/profile/data/profile_repository.dart';
import 'features/splash/view/view.dart';

void main() => runApp(const PreviewApp());

class PreviewApp extends StatelessWidget {
  const PreviewApp({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => AuthBloc(
        gateway: _PreviewAuthGateway(),
        profiles: ProfileRepository(load: () async => <String, dynamic>{}),
      ),
      child: MaterialApp.router(
        title: 'eduSync AI preview',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        routerConfig: _router,
      ),
    );
  }
}

// Change initialLocation to Routes.splash to see the splash screen.
final _router = GoRouter(
  initialLocation: Routes.login,
  routes: [
    GoRoute(path: Routes.login, builder: (_, __) => const LoginPage()),
    GoRoute(
      path: Routes.forgotPassword,
      builder: (_, __) => const ForgotPasswordPage(),
    ),
    GoRoute(path: Routes.splash, builder: (_, __) => const SplashPage()),
  ],
);

/// Pretends to be Supabase: no session, and every sign-in fails after a
/// short wait so the loading spinner is visible.
class _PreviewAuthGateway implements AuthGateway {
  @override
  bool get hasSession => false;

  @override
  Stream<bool> get sessionChanges => const Stream.empty();

  @override
  Future<String?> accessToken() async => null;

  @override
  Future<void> signInWithPassword({
    required String email,
    required String password,
  }) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    throw const SignInFailure();
  }

  @override
  Future<void> signOut() async {}
}