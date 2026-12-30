import 'package:bloc_test/bloc_test.dart';
import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/features/change_password/cubit/change_password_cubit.dart';
import 'package:edusync_ai/features/change_password/data/password_repository.dart';
import 'package:edusync_ai/shared/models/form_status.dart';
import 'package:flutter_test/flutter_test.dart';

const _temporary = 'Temp-Pass-9x!Q';
const _new = 'My-Own-Password-2027';

class _FakePasswords {
  Object? error;
  final calls = <(String, String)>[];

  late final repository = PasswordRepository(
    change: (current, next) async {
      calls.add((current, next));
      final failure = error;
      if (failure != null) throw failure;
    },
  );
}

void main() {
  late _FakePasswords passwords;

  setUp(() => passwords = _FakePasswords());

  ChangePasswordCubit build() => ChangePasswordCubit(passwords.repository);

  ChangePasswordCubit filled({
    String current = _temporary,
    String next = _new,
    String? confirm,
  }) =>
      build()
        ..currentPasswordChanged(current)
        ..newPasswordChanged(next)
        ..confirmPasswordChanged(confirm ?? next);

  group('form checks', () {
    test('empty temporary password, short and mismatched passwords', () async {
      final cubit = filled(current: '', next: 'short', confirm: 'other');
      await cubit.submit();
      expect(cubit.state.currentPasswordError, 'Enter your temporary password.');
      expect(cubit.state.newPasswordError, 'Use at least 8 characters.');
      expect(cubit.state.confirmError, 'Passwords do not match.');
      expect(passwords.calls, isEmpty);
      await cubit.close();
    });

    test('the temporary password cannot be reused (AUTH-08)', () async {
      final cubit = filled(next: _temporary);
      await cubit.submit();
      expect(
        cubit.state.newPasswordError,
        ChangePasswordState.sameAsTemporary,
      );
      expect(passwords.calls, isEmpty);
      await cubit.close();
    });

    test('passwords are never printed', () {
      final text = filled().state.toString();
      expect(text, isNot(contains(_temporary)));
      expect(text, isNot(contains(_new)));
    });
  });

  group('saving', () {
    blocTest<ChangePasswordCubit, ChangePasswordState>(
      'a valid change is sent to the backend and succeeds',
      build: () => filled(),
      act: (cubit) => cubit.submit(),
      expect: () => [
        isA<ChangePasswordState>()
            .having((s) => s.status, 'status', FormStatus.submitting),
        isA<ChangePasswordState>()
            .having((s) => s.status, 'status', FormStatus.success),
      ],
      verify: (_) => expect(passwords.calls.single, (_temporary, _new)),
    );

    for (final (code, message) in const [
      (
        'same_password',
        'Your new password must be different from your temporary password.',
      ),
      ('wrong_current_password', 'Your temporary password is not correct.'),
      ('weak_password', 'Choose a stronger password.'),
      ('account_locked', 'Too many failed attempts. Try again in 15 minutes.'),
    ]) {
      blocTest<ChangePasswordCubit, ChangePasswordState>(
        'backend $code message is shown',
        setUp: () => passwords.error =
            ApiError(code: code, message: message, statusCode: 422),
        build: () => filled(),
        act: (cubit) => cubit.submit(),
        verify: (cubit) {
          expect(cubit.state.status, FormStatus.failure);
          expect(cubit.state.message, message);
        },
      );
    }

    blocTest<ChangePasswordCubit, ChangePasswordState>(
      'any other error gets a generic message',
      setUp: () => passwords.error = const ApiError(
        code: 'internal_error',
        message: 'Something went wrong on our side.',
        statusCode: 500,
      ),
      build: () => filled(),
      act: (cubit) => cubit.submit(),
      verify: (cubit) =>
          expect(cubit.state.message, ChangePasswordCubit.genericError),
    );
  });
}
