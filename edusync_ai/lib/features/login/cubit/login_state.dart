part of 'login_cubit.dart';

final class LoginState extends Equatable {
  const LoginState({
    this.selectedRole = UserRole.student,
    this.universityCode = '',
    this.email = '',
    this.password = '',
    this.obscurePassword = true,
    this.showErrors = false,
  });


  final UserRole selectedRole;
  final String universityCode;
  final String email;
  final String password;
  final bool obscurePassword;

  final bool showErrors;

  String get normalizedCode => universityCode.trim().toUpperCase();

  String? get emailError => showErrors ? AuthValidators.email(email) : null;

  String? get passwordError => showErrors
      ? AuthValidators.requiredField(password, 'Enter your password.')
      : null;

  bool get isValid =>
      AuthValidators.email(email) == null &&
      AuthValidators.requiredField(password, 'x') == null;

  LoginState copyWith({
    UserRole? selectedRole,
    String? universityCode,
    String? email,
    String? password,
    bool? obscurePassword,
    bool? showErrors,
  }) {
    return LoginState(
      selectedRole: selectedRole ?? this.selectedRole,
      universityCode: universityCode ?? this.universityCode,
      email: email ?? this.email,
      password: password ?? this.password,
      obscurePassword: obscurePassword ?? this.obscurePassword,
      showErrors: showErrors ?? this.showErrors,
    );
  }

  @override
  List<Object?> get props => [
        selectedRole,
        universityCode,
        email,
        password,
        obscurePassword,
        showErrors,
      ];

  @override
  String toString() => 'LoginState(role: $selectedRole, code: $normalizedCode, '
      'email: $email, password: ***, showErrors: $showErrors)';
}
