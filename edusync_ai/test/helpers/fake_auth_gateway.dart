import 'package:edusync_ai/core/session/auth_gateway.dart';

class FakeAuthGateway implements AuthGateway {
  bool loggedIn = false;

  @override
  Future<bool> login({
    required String email,
    required String password,
  }) async {
    if (email == 'test@example.com' && password == '123456') {
      loggedIn = true;
      return true;
    }

    return false;
  }

  @override
  Future<void> logout() async {
    loggedIn = false;
  }

  @override
  Future<bool> isLoggedIn() async {
    return loggedIn;
  }
}