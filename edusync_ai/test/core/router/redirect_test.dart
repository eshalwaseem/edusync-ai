import 'package:edusync_ai/core/router/redirect.dart';
import 'package:edusync_ai/core/router/routes.dart';
import 'package:edusync_ai/features/auth/bloc/auth_bloc.dart';
import 'package:edusync_ai/features/auth/models/user_role.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveRedirect', () {
    test('unknown session waits on the splash screen', () {
      const s = AuthState.unknown();
      expect(resolveRedirect(s, Routes.splash), isNull);
      expect(resolveRedirect(s, Routes.student), Routes.splash);
    });

    test('signed-out user is sent to login but may open public routes', () {
      const s = AuthState.unauthenticated();
      expect(resolveRedirect(s, Routes.splash), Routes.login);
      expect(resolveRedirect(s, Routes.admin), Routes.login);
      expect(resolveRedirect(s, Routes.login), isNull);
      expect(resolveRedirect(s, Routes.forgotPassword), isNull);
    });

    test('a reset link allows only the new-password screen (AUTH-10)', () {
      const s = AuthState.resettingPassword();
      expect(resolveRedirect(s, Routes.resetPassword), isNull);
      expect(resolveRedirect(s, Routes.student), Routes.resetPassword);
      expect(resolveRedirect(s, Routes.login), Routes.resetPassword);
      expect(resolveRedirect(s, Routes.splash), Routes.resetPassword);
    });

    test('the new-password screen needs a reset link', () {
      expect(
        resolveRedirect(const AuthState.unauthenticated(), Routes.resetPassword),
        Routes.login,
      );
    });

    test('signed in without a loaded profile waits on the splash', () {
      const s = AuthState.authenticated();
      expect(resolveRedirect(s, Routes.login), Routes.splash);
      expect(resolveRedirect(s, Routes.splash), isNull);
    });

    test('a restored session that could not be checked stays on the splash',
        () {
      const s = AuthState.authenticated(profileError: 'offline');
      expect(resolveRedirect(s, Routes.student), Routes.splash);
      expect(resolveRedirect(s, Routes.splash), isNull);
    });

    test('each role lands on its own home after login', () {
      expect(
        resolveRedirect(
          const AuthState.authenticated(role: UserRole.student),
          Routes.login,
        ),
        Routes.student,
      );
      expect(
        resolveRedirect(
          const AuthState.authenticated(role: UserRole.teacher),
          Routes.splash,
        ),
        Routes.teacher,
      );
      expect(
        resolveRedirect(
          const AuthState.authenticated(role: UserRole.universityAdmin),
          Routes.login,
        ),
        Routes.admin,
      );
    });

    test('a role cannot open another role area (FR-050)', () {
      const s = AuthState.authenticated(role: UserRole.student);
      expect(resolveRedirect(s, Routes.admin), Routes.student);
      expect(resolveRedirect(s, '${Routes.teacher}/courses'), Routes.student);
      expect(resolveRedirect(s, '${Routes.student}/courses/42'), isNull);
    });

    test('every signed-in role may open its own profile (AUTH-15)', () {
      for (final role in UserRole.values) {
        final s = AuthState.authenticated(role: role);
        expect(resolveRedirect(s, Routes.profile), isNull, reason: '$role');
      }
    });

    test('the profile needs sign-in and a changed temporary password', () {
      expect(
        resolveRedirect(const AuthState.unauthenticated(), Routes.profile),
        Routes.login,
      );
      const newcomer = AuthState.authenticated(
        role: UserRole.teacher,
        mustChangePassword: true,
      );
      expect(resolveRedirect(newcomer, Routes.profile), Routes.changePassword);
    });

    test('must-change-password allows only the change screen (FR-006)', () {
      const s = AuthState.authenticated(
        role: UserRole.teacher,
        mustChangePassword: true,
      );
      expect(resolveRedirect(s, Routes.teacher), Routes.changePassword);
      expect(resolveRedirect(s, Routes.changePassword), isNull);
    });

    test('after the password change the user leaves the change screen', () {
      const s = AuthState.authenticated(role: UserRole.teacher);
      expect(resolveRedirect(s, Routes.changePassword), Routes.teacher);
    });
  });
}
