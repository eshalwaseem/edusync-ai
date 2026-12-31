import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/network/api_error.dart';
import '../../../shared/models/form_status.dart';
import '../../auth/utils/auth_validators.dart';
import '../data/password_repository.dart';

class ChangePasswordState extends Equatable {
  const ChangePasswordState({
    this.currentPassword = '',
    this.newPassword = '',
    this.confirmPassword = '',
    this.showErrors = false,
    this.status = FormStatus.editing,
    this.message,
  });

  final String currentPassword;
  final String newPassword;
  final String confirmPassword;
  final bool showErrors;
  final FormStatus status;
  final String? message;

  static const sameAsTemporary =
      'Your new password must be different from your temporary password.';

  String? get currentPasswordError => showErrors
      ? AuthValidators.requiredField(
          currentPassword,
          'Enter your temporary password.',
        )
      : null;

  String? get newPasswordError {
    if (!showErrors) return null;
    final rule = AuthValidators.newPassword(newPassword);
    if (rule != null) return rule;
    // AUTH-08: the temporary password cannot be reused.
    if (newPassword == currentPassword) return sameAsTemporary;
    return null;
  }

  String? get confirmError => showErrors && confirmPassword != newPassword
      ? 'Passwords do not match.'
      : null;

  bool get isValid =>
      currentPassword.isNotEmpty &&
      AuthValidators.newPassword(newPassword) == null &&
      newPassword != currentPassword &&
      confirmPassword == newPassword;

  // Never print passwords, even in debug logs.
  @override
  String toString() =>
      'ChangePasswordState(status: $status, showErrors: $showErrors)';

  @override
  List<Object?> get props =>
      [currentPassword, newPassword, confirmPassword, showErrors, status, message];

  ChangePasswordState copyWith({
    String? currentPassword,
    String? newPassword,
    String? confirmPassword,
    bool? showErrors,
    FormStatus? status,
    String? message,
  }) {
    return ChangePasswordState(
      currentPassword: currentPassword ?? this.currentPassword,
      newPassword: newPassword ?? this.newPassword,
      confirmPassword: confirmPassword ?? this.confirmPassword,
      showErrors: showErrors ?? this.showErrors,
      status: status ?? this.status,
      message: message,
    );
  }
}

class ChangePasswordCubit extends Cubit<ChangePasswordState> {
  ChangePasswordCubit(this._passwords) : super(const ChangePasswordState());

  final PasswordRepository _passwords;

  static const genericError =
      'We could not change your password. Please try again.';

  /// Backend answers whose message is written for the user (AUTH-08).
  static const _shownAsIs = {
    'same_password',
    'wrong_current_password',
    'weak_password',
    'account_locked',
    'rate_limited',
    'timeout',
    'network_error',
  };

  void currentPasswordChanged(String value) =>
      emit(state.copyWith(currentPassword: value, status: FormStatus.editing));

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
    try {
      await _passwords.change(
        currentPassword: state.currentPassword,
        newPassword: state.newPassword,
      );
      emit(state.copyWith(status: FormStatus.success));
    } on ApiError catch (error) {
      emit(
        state.copyWith(
          status: FormStatus.failure,
          message:
              _shownAsIs.contains(error.code) ? error.message : genericError,
        ),
      );
    }
  }
}
