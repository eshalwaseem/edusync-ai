import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../auth/utils/auth_validators.dart';
import '../../../shared/models/form_status.dart';

class ChangePasswordState extends Equatable {
  const ChangePasswordState({
    this.newPassword = '',
    this.confirmPassword = '',
    this.showErrors = false,
    this.status = FormStatus.editing,
    this.message,
  });

  final String newPassword;
  final String confirmPassword;
  final bool showErrors;
  final FormStatus status;
  final String? message;

  String? get newPasswordError =>
      showErrors ? AuthValidators.newPassword(newPassword) : null;

  String? get confirmError => showErrors && confirmPassword != newPassword
      ? 'Passwords do not match.'
      : null;

  bool get isValid =>
      AuthValidators.newPassword(newPassword) == null &&
      confirmPassword == newPassword;

  @override
  String toString() => 'ChangePasswordState(status: $status, showErrors: $showErrors)';

  @override
  List<Object?> get props => [newPassword, confirmPassword, showErrors, status, message];

  ChangePasswordState copyWith({
    String? newPassword,
    String? confirmPassword,
    bool? showErrors,
    FormStatus? status,
    String? message,
  }) {
    return ChangePasswordState(
      newPassword: newPassword ?? this.newPassword,
      confirmPassword: confirmPassword ?? this.confirmPassword,
      showErrors: showErrors ?? this.showErrors,
      status: status ?? this.status,
      message: message,
    );
  }
}


class ChangePasswordCubit extends Cubit<ChangePasswordState> {
  ChangePasswordCubit() : super(const ChangePasswordState());

  void newPasswordChanged(String value) =>
      emit(state.copyWith(newPassword: value, status: FormStatus.editing));

  void confirmPasswordChanged(String value) =>
      emit(state.copyWith(confirmPassword: value, status: FormStatus.editing));

  Future<void> submit() async {
    if (state.status == FormStatus.submitting) return;
    if (!state.isValid) {
      emit(state.copyWith(showErrors: true, status: FormStatus.editing));
      return;
    }
    emit(state.copyWith(showErrors: true, status: FormStatus.submitting));

    emit(
      state.copyWith(
        showErrors: true,
        status: FormStatus.notAvailable,
        message: 'Password change is built in Sprint 2 (AUTH-08).',
      ),
    );
  }
}
