import 'package:edusync_ai/features/forgot_password/cubit/forgot_password_cubit.dart';
import 'package:edusync_ai/shared/models/form_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ForgotPasswordCubit', () {
    test('invalid email shows an error', () async {
      final cubit = ForgotPasswordCubit()..emailChanged('not-an-email');
      await cubit.submit();
      expect(cubit.state.emailError, 'Enter a valid email address.');
      expect(cubit.state.status, FormStatus.editing);
      await cubit.close();
    });

    test('a valid email reaches the Sprint 2 placeholder', () async {
      final cubit = ForgotPasswordCubit()..emailChanged('a@dsu.edu.pk');
      await cubit.submit();
      expect(cubit.state.status, FormStatus.notAvailable);
      expect(cubit.state.message, contains('AUTH-10'));
      await cubit.close();
    });
  });
}
