import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../auth/models/user_role.dart';
import '../../auth/utils/auth_validators.dart';

part 'login_state.dart';

class LoginCubit extends Cubit<LoginState> {
  LoginCubit() : super(const LoginState());

  void roleSelected(UserRole role) => emit(state.copyWith(selectedRole: role));

  void universityCodeChanged(String value) =>
      emit(state.copyWith(universityCode: value));

  void emailChanged(String value) => emit(state.copyWith(email: value));

  void passwordChanged(String value) => emit(state.copyWith(password: value));

  void togglePasswordVisibility() =>
      emit(state.copyWith(obscurePassword: !state.obscurePassword));

  bool validate() {
    emit(state.copyWith(showErrors: true));
    return state.isValid;
  }
}
