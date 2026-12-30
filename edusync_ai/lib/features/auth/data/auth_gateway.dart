import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error.dart';

class SignInFailure implements Exception {
  const SignInFailure([this.message]);
  final String? message;
}

typedef SignInApi = Future<Map<String, dynamic>> Function(
  String email,
  String password,
);

SignInApi signInApiFrom(ApiClient api) => (email, password) => api.postJson(
      'auth/sign-in',
      body: {'email': email, 'password': password},
    );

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
  SupabaseAuthGateway(this._client, {required this._signIn});

  final SupabaseClient _client;
  final SignInApi _signIn;

  static const _shownAsIs = {
    'account_locked',
    'rate_limited',
    'timeout',
    'network_error',
  };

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
    final Map<String, dynamic> session;
    try {
      session = await _signIn(email, password);
    } on ApiError catch (error) {
      throw SignInFailure(
        _shownAsIs.contains(error.code) ? error.message : null,
      );
    }
    final refreshToken = session['refresh_token'];
    if (refreshToken is! String || refreshToken.isEmpty) {
      throw const SignInFailure();
    }
    try {
      await _client.auth.setSession(refreshToken);
    } on AuthException {
      throw const SignInFailure();
    }
  }

  @override
  Future<void> signOut() => _client.auth.signOut();
}
