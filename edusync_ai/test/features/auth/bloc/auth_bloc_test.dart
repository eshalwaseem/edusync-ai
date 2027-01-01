import 'dart:io';

import 'package:bloc_test/bloc_test.dart';
import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/features/auth/bloc/auth_bloc.dart';
import 'package:edusync_ai/features/auth/data/auth_gateway.dart';
import 'package:edusync_ai/features/auth/models/user_role.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_gateway.dart';
import '../../../helpers/fakes.dart';

const _accessDenied = ApiError(
  code: 'access_denied',
  message: 'We could not sign you in.',
  statusCode: 403,
);

const _offline = ApiError(
  code: 'network_error',
  message: "Can't reach the server. Check your connection and try again.",
);

const _signIn = AuthSignInRequested(
  email: 'se231028@dsu.edu.pk',
  password: 'correct-password',
);

final _neverAuthenticated = everyElement(
  isA<AuthState>().having(
    (state) => state.status,
    'status',
    isNot(AuthStatus.authenticated),
  ),
);

void main() {
  late FakeAuthGateway gateway;
  late FakeProfiles profiles;
  late FakeUniversities universities;

  setUp(() {
    gateway = FakeAuthGateway();
    profiles = FakeProfiles();
    universities = FakeUniversities();
  });

  AuthBloc build() => AuthBloc(
        gateway: gateway,
        profiles: profiles.repository,
        universities: universities.repository,
      );

  group('AC-AUTH-1: active user of an active university', () {
    blocTest<AuthBloc, AuthState>(
      'correct details sign in and open the role home screen',
      build: build,
      act: (bloc) => bloc.add(_signIn),
      expect: () => const [
        AuthState.unauthenticated(isSigningIn: true),
        AuthState.authenticated(role: UserRole.student),
      ],
      verify: (_) {
        expect(universities.queries.single, {'email': 'se231028@dsu.edu.pk'});
        expect(profiles.requestedCodes.single, 'DSU');
      },
    );

    blocTest<AuthBloc, AuthState>(
      'a typed university code is sent to /me without a lookup',
      setUp: () => profiles.json = meJson(role: 'teacher'),
      build: build,
      act: (bloc) => bloc.add(
        const AuthSignInRequested(
          email: 'visiting.teacher@gmail.com',
          password: 'correct-password',
          universityCode: ' dsu ',
        ),
      ),
      expect: () => const [
        AuthState.unauthenticated(isSigningIn: true),
        AuthState.authenticated(role: UserRole.teacher),
      ],
      verify: (_) {
        expect(universities.queries, isEmpty);
        expect(profiles.requestedCodes.single, 'DSU');
      },
    );

    blocTest<AuthBloc, AuthState>(
      'first login keeps the must-change-password flag (FR-006)',
      setUp: () => profiles.json = meJson(mustChangePassword: true),
      build: build,
      act: (bloc) => bloc.add(_signIn),
      skip: 1,
      expect: () => const [
        AuthState.authenticated(
          role: UserRole.student,
          mustChangePassword: true,
        ),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'wrong password: generic error, no session, no profile request',
      setUp: () => gateway.signInSucceeds = false,
      build: build,
      act: (bloc) => bloc.add(_signIn),
      expect: () => const [
        AuthState.unauthenticated(isSigningIn: true),
        AuthState.unauthenticated(message: AuthBloc.genericError),
      ],
      verify: (_) {
        expect(gateway.hasSession, isFalse);
        expect(profiles.requestedCodes, isEmpty);
      },
    );
  });

  group('AC-AUTH-2: refused with a generic message', () {
    blocTest<AuthBloc, AuthState>(
      'wrong university, inactive account or suspended university '
      '(backend 403): session ended, generic message, never signed in',
      setUp: () => profiles.error = _accessDenied,
      build: build,
      act: (bloc) => bloc.add(_signIn),
      wait: const Duration(milliseconds: 10),
      expect: () => _neverAuthenticated,
      verify: (bloc) {
        expect(
          bloc.state,
          const AuthState.unauthenticated(message: AuthBloc.genericError),
        );
        expect(gateway.signOutCalls, 1);
        expect(gateway.hasSession, isFalse);
        expect(profiles.repository.cached, isNull);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'unknown email domain without a code: asks for the code, '
      'does not sign in',
      build: build,
      act: (bloc) => bloc.add(
        const AuthSignInRequested(
          email: 'someone@gmail.com',
          password: 'whatever',
        ),
      ),
      expect: () => const [
        AuthState.unauthenticated(isSigningIn: true),
        AuthState.unauthenticated(message: AuthBloc.identifyError),
      ],
      verify: (_) => expect(gateway.signInCalls, 0),
    );

    blocTest<AuthBloc, AuthState>(
      'an unknown profile role is refused',
      setUp: () => profiles.json = meJson(role: 'superuser'),
      build: build,
      act: (bloc) => bloc.add(_signIn),
      wait: const Duration(milliseconds: 10),
      expect: () => _neverAuthenticated,
      verify: (bloc) {
        expect(bloc.state.message, AuthBloc.genericError);
        expect(gateway.signOutCalls, 1);
      },
    );
  });

  group('connection problems', () {
    blocTest<AuthBloc, AuthState>(
      'say so instead of the generic message, and end the new session',
      setUp: () => profiles.error = _offline,
      build: build,
      act: (bloc) => bloc.add(_signIn),
      wait: const Duration(milliseconds: 10),
      expect: () => _neverAuthenticated,
      verify: (bloc) {
        expect(bloc.state.message, _offline.message);
        expect(gateway.signOutCalls, 1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'during the university lookup, before any sign-in',
      setUp: () => universities.error = _offline,
      build: build,
      act: (bloc) => bloc.add(_signIn),
      expect: () => [
        const AuthState.unauthenticated(isSigningIn: true),
        AuthState.unauthenticated(message: _offline.message),
      ],
      verify: (_) => expect(gateway.signInCalls, 0),
    );
  });

  group('session', () {
    blocTest<AuthBloc, AuthState>(
      'a restored session loads the profile without a university check '
      '(FR-009)',
      setUp: () {
        gateway = FakeAuthGateway(hasSession: true);
        profiles.json = meJson(role: 'university_admin');
      },
      build: build,
      expect: () => const [
        AuthState.authenticated(role: UserRole.universityAdmin),
      ],
      verify: (_) => expect(profiles.requestedCodes.single, isNull),
    );

    blocTest<AuthBloc, AuthState>(
      'a restored session of a now inactive account is ended',
      setUp: () {
        gateway = FakeAuthGateway(hasSession: true);
        profiles.error = _accessDenied;
      },
      build: build,
      wait: const Duration(milliseconds: 10),
      verify: (bloc) {
        expect(bloc.state.status, AuthStatus.unauthenticated);
        expect(gateway.signOutCalls, 1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'sign-out ends the session (FR-010)',
      setUp: () => gateway = FakeAuthGateway(hasSession: true),
      build: build,
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(const AuthSignOutRequested());
      },
      expect: () => const [
        AuthState.authenticated(role: UserRole.student),
        AuthState.unauthenticated(),
      ],
    );
  });

  group('RBAC-06: role changes from the next request', () {
    blocTest<AuthBloc, AuthState>(
      'a new role moves the user to the new home screen',
      setUp: () => gateway = FakeAuthGateway(hasSession: true),
      build: build,
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        profiles.json = meJson(role: 'teacher');
        bloc.add(const AuthProfileRefreshRequested());
      },
      expect: () => const [
        AuthState.authenticated(role: UserRole.student),
        AuthState.authenticated(role: UserRole.teacher),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'the same role changes nothing',
      setUp: () => gateway = FakeAuthGateway(hasSession: true),
      build: build,
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(const AuthProfileRefreshRequested());
      },
      expect: () => const [AuthState.authenticated(role: UserRole.student)],
    );

    blocTest<AuthBloc, AuthState>(
      'a failed reload keeps the current screen',
      setUp: () => gateway = FakeAuthGateway(hasSession: true),
      build: build,
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        profiles.error = _offline;
        bloc.add(const AuthProfileRefreshRequested());
      },
      expect: () => const [AuthState.authenticated(role: UserRole.student)],
      verify: (_) => expect(gateway.signOutCalls, 0),
    );

    blocTest<AuthBloc, AuthState>(
      'signed out: nothing to reload',
      build: build,
      act: (bloc) => bloc.add(const AuthProfileRefreshRequested()),
      expect: () => const <AuthState>[],
      verify: (_) => expect(profiles.requestedCodes, isEmpty),
    );
  });

  group('AC-AUTH-5: session across restarts (AUTH-12)', () {
    const serverDown = ApiError(
      code: 'internal_error',
      message: 'Something went wrong. Please try again.',
      statusCode: 503,
    );
    const expired = ApiError(
      code: 'unauthorized',
      message: 'Sign in again.',
      statusCode: 401,
    );

    blocTest<AuthBloc, AuthState>(
      'restarting offline keeps the user signed in and offers a retry',
      setUp: () {
        gateway = FakeAuthGateway(hasSession: true);
        profiles.error = _offline;
      },
      build: build,
      expect: () => [
        AuthState.authenticated(profileError: _offline.message),
      ],
      verify: (_) => expect(gateway.signOutCalls, 0),
    );

    blocTest<AuthBloc, AuthState>(
      'a server error on restart also keeps the session',
      setUp: () {
        gateway = FakeAuthGateway(hasSession: true);
        profiles.error = serverDown;
      },
      build: build,
      expect: () => [
        AuthState.authenticated(profileError: serverDown.message),
      ],
      verify: (_) => expect(gateway.signOutCalls, 0),
    );

    blocTest<AuthBloc, AuthState>(
      '"Try again" loads the profile once the connection is back',
      setUp: () {
        gateway = FakeAuthGateway(hasSession: true);
        profiles.error = _offline;
      },
      build: build,
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        profiles.error = null;
        bloc.add(const AuthProfileRetried());
      },
      expect: () => [
        AuthState.authenticated(profileError: _offline.message),
        const AuthState.authenticated(),
        const AuthState.authenticated(role: UserRole.student),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'a token that cannot be refreshed returns to the login screen',
      setUp: () => gateway = FakeAuthGateway(hasSession: true),
      build: build,
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        gateway.endSession();
      },
      expect: () => const [
        AuthState.authenticated(role: UserRole.student),
        AuthState.unauthenticated(notice: AuthBloc.sessionEnded),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'a refresh failure while loading the profile is not shown twice',
      setUp: () {
        gateway = FakeAuthGateway(hasSession: true);
        profiles.error = expired;
      },
      build: build,
      act: (_) => gateway.endSession(),
      wait: const Duration(milliseconds: 10),
      expect: () => const [
        AuthState.unauthenticated(notice: AuthBloc.sessionEnded),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'a token the server no longer accepts ends the session',
      setUp: () {
        gateway = FakeAuthGateway(hasSession: true);
        profiles.error = expired;
      },
      build: build,
      wait: const Duration(milliseconds: 10),
      expect: () => const [
        AuthState.unauthenticated(notice: AuthBloc.sessionEnded),
      ],
      verify: (_) => expect(gateway.signOutCalls, 1),
    );

    blocTest<AuthBloc, AuthState>(
      'signing out does not say the session ended',
      setUp: () => gateway = FakeAuthGateway(hasSession: true),
      build: build,
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(const AuthSignOutRequested());
      },
      wait: const Duration(milliseconds: 10),
      expect: () => const [
        AuthState.authenticated(role: UserRole.student),
        AuthState.unauthenticated(),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'signing out offline still shows the login screen',
      setUp: () => gateway = _OfflineSignOutGateway(),
      build: build,
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(const AuthSignOutRequested());
      },
      wait: const Duration(milliseconds: 10),
      expect: () => const [
        AuthState.authenticated(role: UserRole.student),
        AuthState.unauthenticated(),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'no saved session starts on the login screen',
      build: build,
      expect: () => const <AuthState>[],
      verify: (bloc) {
        expect(bloc.state, const AuthState.unauthenticated());
        expect(profiles.requestedCodes, isEmpty);
      },
    );
  });

  group('AUTH-08: lockout and first-login password change', () {
    const locked = 'Too many failed attempts. Try again in 15 minutes.';

    blocTest<AuthBloc, AuthState>(
      'a locked account shows the lock message, not the generic one',
      setUp: () => gateway
        ..signInSucceeds = false
        ..failureMessage = locked,
      build: build,
      act: (bloc) => bloc.add(_signIn),
      expect: () => const [
        AuthState.unauthenticated(isSigningIn: true),
        AuthState.unauthenticated(message: locked),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'a wrong password still shows the generic message',
      setUp: () => gateway.signInSucceeds = false,
      build: build,
      act: (bloc) => bloc.add(_signIn),
      expect: () => const [
        AuthState.unauthenticated(isSigningIn: true),
        AuthState.unauthenticated(message: AuthBloc.genericError),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'after the password change the user reaches their home screen',
      build: build,
      seed: () => const AuthState.authenticated(
        role: UserRole.teacher,
        mustChangePassword: true,
      ),
      act: (bloc) async {
        await profiles.repository.fetchMe();
        bloc.add(const AuthPasswordChanged());
      },
      expect: () => const [AuthState.authenticated(role: UserRole.teacher)],
      verify: (_) {
        expect(profiles.repository.cached, isNull);
      },
    );
  });

  group('AUTH-10: password reset links', () {
    blocTest<AuthBloc, AuthState>(
      'a valid link opens only the new-password screen',
      build: build,
      act: (bloc) => gateway.openResetLink(ResetLink.opened),
      expect: () => const [AuthState.resettingPassword()],
    );

    blocTest<AuthBloc, AuthState>(
      'the link session does not sign the user in to their home screen',
      build: build,
      seed: () => const AuthState.resettingPassword(),
      act: (bloc) =>
          gateway.signInWithPassword(email: 'a@dsu.edu.pk', password: 'x'),
      expect: () => const <AuthState>[],
    );

    blocTest<AuthBloc, AuthState>(
      'an expired or used link says so and points to a new request',
      build: build,
      act: (bloc) => gateway.openResetLink(ResetLink.invalid),
      expect: () => const [
        AuthState.unauthenticated(message: AuthBloc.resetLinkInvalid),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'an old link does not disturb someone already signed in',
      build: build,
      seed: () => const AuthState.authenticated(role: UserRole.student),
      act: (bloc) => gateway.openResetLink(ResetLink.invalid),
      expect: () => const <AuthState>[],
    );

    blocTest<AuthBloc, AuthState>(
      'after saving, the user signs in again with the new password',
      build: build,
      seed: () => const AuthState.resettingPassword(),
      act: (bloc) => bloc.add(const AuthNewPasswordSaved()),
      expect: () => const [
        AuthState.unauthenticated(notice: AuthBloc.passwordResetDone),
      ],
      verify: (_) => expect(gateway.signOutCalls, 1),
    );
  });
}

class _OfflineSignOutGateway extends FakeAuthGateway {
  _OfflineSignOutGateway() : super(hasSession: true);

  @override
  Future<void> signOut() async {
    await super.signOut();
    throw const SocketException('offline');
  }
}
