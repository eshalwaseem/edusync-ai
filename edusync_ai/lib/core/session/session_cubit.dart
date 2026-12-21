import 'auth_gateway.dart';

enum SessionStatus {
  initial,
  authenticated,
  unauthenticated,
}

class SessionCubit {
  final AuthGateway authGateway;

  SessionStatus status = SessionStatus.initial;

  SessionCubit(this.authGateway);

  Future<bool> login({
    required String email,
    required String password,
  }) async {
    final result = await authGateway.login(
      email: email,
      password: password,
    );

    status = result
        ? SessionStatus.authenticated
        : SessionStatus.unauthenticated;

    return result;
  }

  Future<void> logout() async {
    await authGateway.logout();
    status = SessionStatus.unauthenticated;
  }
}
