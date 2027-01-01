import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/auth_links.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_error.dart';

class SignInFailure implements Exception {
  const SignInFailure([this.message]);

  final String? message;
}

enum ResetLink {
  opened,

  invalid,
}

class PasswordResetFailure implements Exception {
  const PasswordResetFailure(this.message);

  final String message;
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

  Future<String?> refreshAccessToken();

  Future<void> signInWithPassword({
    required String email,
    required String password,
  });

  Future<void> signOut();

  Stream<ResetLink> get resetLinks;

  Future<void> requestPasswordReset(String email);

  Future<void> setNewPassword(String password);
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
      .where((state) => state.event != AuthChangeEvent.passwordRecovery)
      .map((state) => state.session != null)
      .distinct()
      // Errors from links are reported on [resetLinks].
      .handleError((Object _) {});

  @override
  Stream<ResetLink> get resetLinks => _client.auth.onAuthStateChange.transform(
        StreamTransformer<AuthState, ResetLink>.fromHandlers(
          handleData: (state, sink) {
            if (state.event == AuthChangeEvent.passwordRecovery) {
              sink.add(ResetLink.opened);
            }
          },
          handleError: (error, stackTrace, sink) {
            if (error is AuthException) sink.add(ResetLink.invalid);
          },
        ),
      );

  static const _linkExpired =
      'This reset link has expired. Request a new one.';

  static const _offline =
      "Can't reach the server. Check your connection and try again.";

  @override
  Future<void> requestPasswordReset(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(
        email,
        redirectTo: AuthLinks.resetPassword,
      );
    } on AuthRetryableFetchException {
      throw const PasswordResetFailure(_offline);
    } on AuthException catch (error) {
      if (error.statusCode == '429' ||
          error.code == 'over_email_send_rate_limit') {
        throw const PasswordResetFailure(
          'Too many reset emails were sent. Please wait 1 hour, then try again.',
        );
      }
      throw const PasswordResetFailure(
        'We could not send the email. Please try again.',
      );
    }
  }

  @override
  Future<void> setNewPassword(String password) async {
    try {
      await _client.auth.updateUser(UserAttributes(password: password));
    } on AuthRetryableFetchException {
      throw const PasswordResetFailure(_offline);
    } on AuthSessionMissingException {
      throw const PasswordResetFailure(_linkExpired);
    } on AuthException catch (error) {
      throw PasswordResetFailure(switch (error.code) {
        'same_password' =>
          'Your new password must be different from your old password.',
        'weak_password' =>
          'Choose a stronger password: longer, with letters, numbers and symbols.',
        'session_not_found' || 'session_expired' || 'bad_jwt' => _linkExpired,
        _ => 'We could not save your password. Please try again.',
      });
    }
  }

  @override
  Future<String?> accessToken() async {
    final session = _client.auth.currentSession;
    if (session == null || !session.isExpired) return session?.accessToken;
    try {
      final refreshed = await _client.auth.refreshSession();
      return refreshed.session?.accessToken;
    } on AuthRetryableFetchException {
      return session.accessToken;
    } on AuthException {
      return null;
    } on Object {
      return session.accessToken;
    }
  }

  @override
  Future<String?> refreshAccessToken() async {
    if (_client.auth.currentSession == null) return null;
    try {
      final refreshed = await _client.auth.refreshSession();
      return refreshed.session?.accessToken;
    } on AuthRetryableFetchException {
      rethrow;
    } on AuthException {
      return null;
    }
  }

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
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } on Object {
      return;
    }
  }
}
