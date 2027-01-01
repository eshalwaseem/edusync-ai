import 'package:edusync_ai/features/auth/data/auth_gateway.dart';
import 'package:edusync_ai/features/reset_password/cubit/reset_password_cubit.dart';
import 'package:edusync_ai/shared/models/form_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_gateway.dart';

void main() {
  late FakeAuthGateway gateway;

  setUp(() => gateway = FakeAuthGateway());
  tearDown(() => gateway.dispose());

  ResetPasswordCubit filled(String next, [String? confirm]) =>
      ResetPasswordCubit(gateway)
        ..newPasswordChanged(next)
        ..confirmPasswordChanged(confirm ?? next);

  test('short and mismatched passwords are not sent', () async {
    final cubit = filled('short', 'other');
    await cubit.submit();
    expect(cubit.state.newPasswordError, 'Use at least 8 characters.');
    expect(cubit.state.confirmError, 'Passwords do not match.');
    expect(gateway.newPasswords, isEmpty);
    await cubit.close();
  });

  test('a valid password is saved', () async {
    final cubit = filled('New-Password-2027');
    await cubit.submit();
    expect(gateway.newPasswords.single, 'New-Password-2027');
    expect(cubit.state.status, FormStatus.success);
    await cubit.close();
  });

  test('an expired link or a refused password shows the message', () async {
    gateway.resetFailure = const PasswordResetFailure(
      'This reset link has expired. Request a new one.',
    );
    final cubit = filled('New-Password-2027');
    await cubit.submit();
    expect(cubit.state.status, FormStatus.failure);
    expect(cubit.state.message, contains('expired'));
    await cubit.close();
  });

  test('passwords are never printed', () {
    expect(filled('New-Password-2027').state.toString(),
        isNot(contains('New-Password-2027')));
  });
}
