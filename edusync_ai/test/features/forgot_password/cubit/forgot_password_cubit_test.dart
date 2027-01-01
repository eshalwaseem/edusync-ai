import 'package:edusync_ai/features/auth/data/auth_gateway.dart';
import 'package:edusync_ai/features/forgot_password/cubit/forgot_password_cubit.dart';
import 'package:edusync_ai/shared/models/form_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_gateway.dart';

void main() {
  late FakeAuthGateway gateway;

  setUp(() => gateway = FakeAuthGateway());
  tearDown(() => gateway.dispose());

  group('ForgotPasswordCubit (AUTH-10)', () {
    test('invalid email shows an error and sends nothing', () async {
      final cubit = ForgotPasswordCubit(gateway)..emailChanged('not-an-email');
      await cubit.submit();
      expect(cubit.state.emailError, 'Enter a valid email address.');
      expect(cubit.state.status, FormStatus.editing);
      expect(gateway.resetRequests, isEmpty);
      await cubit.close();
    });

    test('a valid email asks for the link and shows the same message for any address',
        () async {
      final cubit = ForgotPasswordCubit(gateway)
        ..emailChanged('  Test.Student@DSU.edu.pk ');
      await cubit.submit();
      expect(gateway.resetRequests.single, 'test.student@dsu.edu.pk');
      expect(cubit.state.status, FormStatus.success);
      expect(cubit.state.message, ForgotPasswordCubit.sent);
      expect(cubit.state.message, startsWith('If an account exists'));
      await cubit.close();
    });

    test('a refused request shows its message', () async {
      gateway.resetFailure = const PasswordResetFailure(
        'Too many reset emails were sent. Please wait 1 hour, then try again.',
      );
      final cubit = ForgotPasswordCubit(gateway)..emailChanged('a@dsu.edu.pk');
      await cubit.submit();
      expect(cubit.state.status, FormStatus.failure);
      expect(cubit.state.message, contains('Too many reset emails'));
      await cubit.close();
    });
  });
}
