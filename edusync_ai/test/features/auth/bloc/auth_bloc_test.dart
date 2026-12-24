import 'package:bloc_test/bloc_test.dart';
import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/features/auth/bloc/auth_bloc.dart';
import 'package:edusync_ai/features/auth/models/user_role.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_gateway.dart';
import '../../../helpers/profiles.dart';

void main() {
  group('AuthBloc', () {
    test('starts unauthenticated when there is no session', () async {
      final bloc =
          AuthBloc(gateway: FakeAuthGateway(), profiles: fakeProfiles());
      expect(bloc.state, const AuthState.unauthenticated());
      await bloc.close();
    });

    blocTest<AuthBloc, AuthState>(
      'restored session loads role and must-change flag (FR-009, FR-012)',
      build: () => AuthBloc(
        gateway: FakeAuthGateway(hasSession: true),
        profiles: fakeProfiles(
          json: meJson(role: 'teacher', mustChangePassword: true),
        ),
      ),
      expect: () => const [
        AuthState.authenticated(
          role: UserRole.teacher,
          mustChangePassword: true,
        ),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'successful sign-in: signing in, then session, then role (FR-001)',
      build: () =>
          AuthBloc(gateway: FakeAuthGateway(), profiles: fakeProfiles()),
      act: (bloc) => bloc.add(
        const AuthSignInRequested(
          email: 'se231028@dsu.edu.pk',
          password: 'secret123',
        ),
      ),
      expect: () => const [
        AuthState.unauthenticated(isSigningIn: true),
        AuthState.authenticated(),
        AuthState.authenticated(role: UserRole.student),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'wrong details show one generic message (FR-004)',
      build: () => AuthBloc(
        gateway: FakeAuthGateway(signInSucceeds: false),
        profiles: fakeProfiles(),
      ),
      act: (bloc) => bloc.add(
        const AuthSignInRequested(email: 'a@dsu.edu.pk', password: 'wrong'),
      ),
      expect: () => const [
        AuthState.unauthenticated(isSigningIn: true),
        AuthState.unauthenticated(message: AuthBloc.genericError),
      ],
    );

    final failingGateway = FakeAuthGateway(hasSession: true);
    blocTest<AuthBloc, AuthState>(
      'a failed profile load signs out with a generic message',
      build: () => AuthBloc(
        gateway: failingGateway,
        profiles: fakeProfiles(
          error: const ApiError(
            code: 'forbidden',
            message: 'x',
            statusCode: 403,
          ),
        ),
      ),
      expect: () => const [
        AuthState.unauthenticated(message: AuthBloc.genericError),
      ],
      verify: (_) => expect(failingGateway.signOutCalls, 1),
    );

    blocTest<AuthBloc, AuthState>(
      'an unknown role is refused',
      build: () => AuthBloc(
        gateway: FakeAuthGateway(hasSession: true),
        profiles: fakeProfiles(json: meJson(role: 'superuser')),
      ),
      expect: () => const [
        AuthState.unauthenticated(message: AuthBloc.genericError),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'sign-out ends the session (FR-010)',
      build: () => AuthBloc(
        gateway: FakeAuthGateway(hasSession: true),
        profiles: fakeProfiles(),
      ),
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(const AuthSignOutRequested());
      },
      expect: () => const [
        AuthState.authenticated(role: UserRole.student),
        AuthState.unauthenticated(),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'password change clears the must-change flag (FR-006)',
      build: () => AuthBloc(
        gateway: FakeAuthGateway(hasSession: true),
        profiles: fakeProfiles(json: meJson(mustChangePassword: true)),
      ),
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(const AuthPasswordChanged());
      },
      expect: () => const [
        AuthState.authenticated(
          role: UserRole.student,
          mustChangePassword: true,
        ),
        AuthState.authenticated(role: UserRole.student),
      ],
    );
  });
}
