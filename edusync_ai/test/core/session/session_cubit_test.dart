import 'package:flutter_test/flutter_test.dart';
import 'package:edusync_ai/core/session/session_cubit.dart';
import '../../helpers/fake_auth_gateway.dart';

void main() {
  late FakeAuthGateway fakeAuthGateway;
  late SessionCubit sessionCubit;

  setUp(() {
    fakeAuthGateway = FakeAuthGateway();
    sessionCubit = SessionCubit(fakeAuthGateway);
  });

  group('SessionCubit Tests', () {
    test('Initial session status should be initial', () {
      expect(sessionCubit.status, SessionStatus.initial);
    });

    test('Successful login should authenticate user', () async {
      final result = await sessionCubit.login(
        email: 'test@example.com',
        password: '123456',
      );

      expect(result, true);
      expect(sessionCubit.status, SessionStatus.authenticated);
    });

    test('Invalid login should not authenticate user', () async {
      final result = await sessionCubit.login(
        email: 'wrong@example.com',
        password: 'wrong',
      );

      expect(result, false);
      expect(sessionCubit.status, SessionStatus.unauthenticated);
    });

    test('Logout should change session status', () async {
      await sessionCubit.login(
        email: 'test@example.com',
        password: '123456',
      );

      await sessionCubit.logout();

      expect(sessionCubit.status, SessionStatus.unauthenticated);
    });
  });
}