import 'dart:async';

import 'package:edusync_ai/features/auth/data/auth_gateway.dart';

class FakeAuthGateway implements AuthGateway {
  FakeAuthGateway({this._hasSession = false, this.signInSucceeds = true});

  bool _hasSession;
  bool signInSucceeds;

  String? failureMessage;
  final _changes = StreamController<bool>.broadcast();
  final _resetLinks = StreamController<ResetLink>.broadcast();

  PasswordResetFailure? resetFailure;
  final resetRequests = <String>[];
  final newPasswords = <String>[];
  int signInCalls = 0;
  int signOutCalls = 0;

  @override
  bool get hasSession => _hasSession;

  @override
  Stream<bool> get sessionChanges => _changes.stream;

  @override
  Future<String?> accessToken() async => _hasSession ? 'test-token' : null;

  @override
  Future<void> signInWithPassword({
    required String email,
    required String password,
  }) async {
    signInCalls++;
    if (!signInSucceeds) throw SignInFailure(failureMessage);
    _hasSession = true;
    _changes.add(true);
  }

  /// What [refreshAccessToken] returns; set [refreshError] to simulate offline.
  String? refreshedToken = 'refreshed-token';
  Object? refreshError;
  int refreshCalls = 0;

  @override
  Future<String?> refreshAccessToken() async {
    refreshCalls++;
    final error = refreshError;
    if (error != null) throw error;
    return refreshedToken;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    _hasSession = false;
    _changes.add(false);
  }

  void endSession() {
    _hasSession = false;
    _changes.add(false);
  }

  @override
  Stream<ResetLink> get resetLinks => _resetLinks.stream;

  /// Simulates opening a reset link from the email.
  void openResetLink(ResetLink link) => _resetLinks.add(link);

  @override
  Future<void> requestPasswordReset(String email) async {
    resetRequests.add(email);
    final failure = resetFailure;
    if (failure != null) throw failure;
  }

  @override
  Future<void> setNewPassword(String password) async {
    newPasswords.add(password);
    final failure = resetFailure;
    if (failure != null) throw failure;
  }

  Future<void> dispose() async {
    await _changes.close();
    await _resetLinks.close();
  }
}
