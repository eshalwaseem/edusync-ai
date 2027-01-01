import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../shared/models/form_status.dart';
import '../../auth/data/auth_gateway.dart';
import '../../auth/utils/auth_validators.dart';

class ForgotPasswordState extends Equatable {
  const ForgotPasswordState({
    this.email = '',
    this.showErrors = false,
    this.status = FormStatus.editing,
    this.message,
  });

  final String email;
  final bool showErrors;
  final FormStatus status;
  final String? message;

  String? get emailError => showErrors ? AuthValidators.email(email) : null;

  @override
  List<Object?> get props => [email, showErrors, status, message];

  ForgotPasswordState copyWith({
    String? email,
    bool? showErrors,
    FormStatus? status,
    String? message,
  }) {
    return ForgotPasswordState(
      email: email ?? this.email,
      showErrors: showErrors ?? this.showErrors,
      status: status ?? this.status,
      message: message,
    );
  }
}

class ForgotPasswordCubit extends Cubit<ForgotPasswordState> {
  ForgotPasswordCubit(this._gateway) : super(const ForgotPasswordState());

  final AuthGateway _gateway;

  static const sent =
      'If an account exists for this email, we have sent a link to choose a '
      'new password. Open it on this phone. It expires in 15 minutes.';

  void emailChanged(String value) =>
      emit(state.copyWith(email: value, status: FormStatus.editing));

  Future<void> submit() async {
    if (state.status == FormStatus.submitting) return;
    if (AuthValidators.email(state.email) != null) {
      emit(state.copyWith(showErrors: true, status: FormStatus.editing));
      return;
    }
    emit(state.copyWith(showErrors: true, status: FormStatus.submitting));
    try {
      await _gateway.requestPasswordReset(state.email.trim().toLowerCase());
      emit(state.copyWith(status: FormStatus.success, message: sent));
    } on PasswordResetFailure catch (failure) {
      emit(state.copyWith(status: FormStatus.failure, message: failure.message));
    }
  }
}
