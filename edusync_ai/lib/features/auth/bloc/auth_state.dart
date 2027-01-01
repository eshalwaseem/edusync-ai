part of 'auth_bloc.dart';

enum AuthStatus {
  unknown,
  unauthenticated,
  authenticated,

  resettingPassword,
}

final class AuthState extends Equatable {
  const AuthState.unknown()
      : status = AuthStatus.unknown,
        role = null,
        mustChangePassword = false,
        isSigningIn = false,
        message = null,
        notice = null;


  const AuthState.unauthenticated({
    this.message,
    this.notice,
    this.isSigningIn = false,
  })  : status = AuthStatus.unauthenticated,
        role = null,
        mustChangePassword = false;

  const AuthState.authenticated({this.role, this.mustChangePassword = false})
      : status = AuthStatus.authenticated,
        isSigningIn = false,
        message = null,
        notice = null;

  const AuthState.resettingPassword()
      : status = AuthStatus.resettingPassword,
        role = null,
        mustChangePassword = false,
        isSigningIn = false,
        message = null,
        notice = null;

  final AuthStatus status;
  final UserRole? role;
  final bool mustChangePassword;
  final bool isSigningIn;
  final String? message;

  final String? notice;

  bool get profileLoaded => status == AuthStatus.authenticated && role != null;

  @override
  List<Object?> get props =>
      [status, role, mustChangePassword, isSigningIn, message, notice];
}
