import 'package:bloc_test/bloc_test.dart';
import 'package:edusync_ai/features/auth/models/user_role.dart';
import 'package:edusync_ai/features/login/cubit/login_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LoginCubit', () {
    test('starts as Student with hidden password and no errors', () {
      final cubit = LoginCubit();
      expect(cubit.state, const LoginState());
      expect(cubit.state.selectedRole, UserRole.student);
      expect(cubit.state.emailError, isNull);
      cubit.close();
    });

    blocTest<LoginCubit, LoginState>(
      'role, code and visibility changes update the state',
      build: LoginCubit.new,
      act: (cubit) => cubit
        ..roleSelected(UserRole.teacher)
        ..universityCodeChanged(' dsu ')
        ..togglePasswordVisibility(),
      expect: () => const [
        LoginState(selectedRole: UserRole.teacher),
        LoginState(selectedRole: UserRole.teacher, universityCode: ' dsu '),
        LoginState(
          selectedRole: UserRole.teacher,
          universityCode: ' dsu ',
          obscurePassword: false,
        ),
      ],
      verify: (cubit) => expect(cubit.state.normalizedCode, 'DSU'),
    );

    test('validate on an empty form shows errors and returns false', () {
      final cubit = LoginCubit();
      expect(cubit.validate(), isFalse);
      expect(cubit.state.emailError, 'Enter your university email.');
      expect(cubit.state.passwordError, 'Enter your password.');
      cubit.close();
    });

    test('validate on a filled form returns true', () {
      final cubit = LoginCubit()
        ..emailChanged('se231028@dsu.edu.pk')
        ..passwordChanged('secret123');
      expect(cubit.validate(), isTrue);
      cubit.close();
    });

    test('the password never appears in toString', () {
      final cubit = LoginCubit()..passwordChanged('secret123');
      expect(cubit.state.toString(), isNot(contains('secret123')));
      cubit.close();
    });
  });
}
