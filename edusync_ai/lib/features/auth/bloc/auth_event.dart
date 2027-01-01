part of 'auth_bloc.dart';

sealed class AuthEvent extends Equatable {
  const AuthEvent();

  @override
  List<Object?> get props => [];
}

final class AuthSignInRequested extends AuthEvent {
  const AuthSignInRequested({
    required this.email,
    required this.password,
    this.universityCode = '',
  });

  final String email;
  final String password;

  final String universityCode;

  @override
  List<Object?> get props => [email, password, universityCode];

  @override
  String toString() =>
      'AuthSignInRequested(email: $email, code: $universityCode, password: ***)';
}

final class AuthSignOutRequested extends AuthEvent {
  const AuthSignOutRequested();
}

final class AuthPasswordChanged extends AuthEvent {
  const AuthPasswordChanged();
}

final class AuthNewPasswordSaved extends AuthEvent {
  const AuthNewPasswordSaved();
}

final class AuthProfileRefreshRequested extends AuthEvent {
  const AuthProfileRefreshRequested();
}

final class AuthProfileRetried extends AuthEvent {
  const AuthProfileRetried();
}

final class _AuthResetLinkReceived extends AuthEvent {
  const _AuthResetLinkReceived(this.link);

  final ResetLink link;

  @override
  List<Object?> get props => [link];
}

final class _AuthSessionChanged extends AuthEvent {
  const _AuthSessionChanged(this.hasSession);

  final bool hasSession;

  @override
  List<Object?> get props => [hasSession];
}

final class _AuthProfileRequested extends AuthEvent {
  const _AuthProfileRequested();
}
