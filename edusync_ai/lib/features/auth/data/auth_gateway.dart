import 'package:supabase_flutter/supabase_flutter.dart';


class SignInFailure implements Exception {
  const SignInFailure();
}


abstract interface class AuthGateway {
  bool get hasSession;

  Stream<bool> get sessionChanges;

  Future<String?> accessToken();

  Future<void> signInWithPassword({
    required String email,
    required String password,
  });

  Future<void> signOut();
}

class SupabaseAuthGateway implements AuthGateway {
  SupabaseAuthGateway(this._client);

  final SupabaseClient _client;

  @override
  bool get hasSession => _client.auth.currentSession != null;

  @override
  Stream<bool> get sessionChanges => _client.auth.onAuthStateChange
      .map((event) => event.session != null)
      .distinct();

  @override
  Future<String?> accessToken() async =>
      _client.auth.currentSession?.accessToken;

  @override
  Future<void> signInWithPassword({
    required String email,
    required String password,
  }) async {
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
    } on AuthException {
      throw const SignInFailure();
    }
  }

  @override
  Future<void> signOut() => _client.auth.signOut();
}
