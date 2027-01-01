import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../shared/models/form_status.dart';
import '../../../shared/widgets/state_views.dart';
import '../data/profile_repository.dart';
import '../models/user_profile.dart';

class EditProfileCubit extends Cubit<EditProfileState> {
  EditProfileCubit(this._repository, {required UserProfile profile})
      : super(
          EditProfileState(fullName: profile.fullName, phone: profile.phone ?? ''),
        );

  final ProfileRepository _repository;

  static final _phone = RegExp(r'^\+?[0-9][0-9 ()\-]*$');

  static String? nameError(String value) {
    final name = value.trim();
    if (name.isEmpty) return 'Enter your name.';
    if (name.length > 100) return 'Use at most 100 characters.';
    return null;
  }

  static String? phoneError(String value) {
    final phone = value.trim();
    if (phone.isEmpty) return null; // optional
    final digits = phone.replaceAll(RegExp('[^0-9]'), '').length;
    if (!_phone.hasMatch(phone) || digits < 7 || digits > 15) {
      return 'Enter a phone number with 7 to 15 digits, e.g. +92 300 1234567.';
    }
    return null;
  }

  void fullNameChanged(String value) =>
      emit(state.copyWith(fullName: value, status: FormStatus.editing));

  void phoneChanged(String value) =>
      emit(state.copyWith(phone: value, status: FormStatus.editing));

  Future<UserProfile?> save() async {
    if (state.status == FormStatus.submitting) return null;
    if (nameError(state.fullName) != null || phoneError(state.phone) != null) {
      emit(state.copyWith(showErrors: true, status: FormStatus.editing));
      return null;
    }
    emit(state.copyWith(status: FormStatus.submitting, showErrors: true));
    try {
      final profile = await _repository.update(
        fullName: state.fullName,
        phone: state.phone,
      );
      emit(
        EditProfileState(
          fullName: profile.fullName,
          phone: profile.phone ?? '',
          status: FormStatus.success,
          message: 'Your profile was saved.',
        ),
      );
      return profile;
    } on Object catch (error) {
      emit(
        state.copyWith(
          status: FormStatus.failure,
          message: errorMessageOf(error),
        ),
      );
      return null;
    }
  }
}

final class EditProfileState extends Equatable {
  const EditProfileState({
    required this.fullName,
    required this.phone,
    this.status = FormStatus.editing,
    this.showErrors = false,
    this.message,
  });

  final String fullName;
  final String phone;
  final FormStatus status;
  final bool showErrors;
  final String? message;

  String? get fullNameError =>
      showErrors ? EditProfileCubit.nameError(fullName) : null;
  String? get phoneError =>
      showErrors ? EditProfileCubit.phoneError(phone) : null;

  EditProfileState copyWith({
    String? fullName,
    String? phone,
    FormStatus? status,
    bool? showErrors,
    String? message,
  }) =>
      EditProfileState(
        fullName: fullName ?? this.fullName,
        phone: phone ?? this.phone,
        status: status ?? this.status,
        showErrors: showErrors ?? this.showErrors,
        message: message,
      );

  @override
  List<Object?> get props => [fullName, phone, status, showErrors, message];
}
