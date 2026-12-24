import 'package:edusync_ai/features/change_password/cubit/change_password_cubit.dart';
import 'package:edusync_ai/shared/models/form_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChangePasswordCubit', () {
    test('short and mismatched passwords show errors', () async {
      final cubit = ChangePasswordCubit()
        ..newPasswordChanged('short')
        ..confirmPasswordChanged('other');
      await cubit.submit();
      expect(cubit.state.newPasswordError, 'Use at least 8 characters.');
      expect(cubit.state.confirmError, 'Passwords do not match.');
      await cubit.close();
    });

    test('matching passwords reach the Sprint 2 placeholder', () async {
      final cubit = ChangePasswordCubit()
        ..newPasswordChanged('longenough1')
        ..confirmPasswordChanged('longenough1');
      await cubit.submit();
      expect(cubit.state.status, FormStatus.notAvailable);
      await cubit.close();
    });
  });
}
