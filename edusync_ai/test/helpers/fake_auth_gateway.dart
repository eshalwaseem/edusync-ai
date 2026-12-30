import 'dart:async';

import 'package:edusync_ai/features/auth/data/auth_gateway.dart';

class FakeAuthGateway implements AuthGateway {
  FakeAuthGateway({this._hasSession = false, this.signInSucceeds = true});

  bool _hasSession;
  bool signInSucceeds;

  String? failureMessage;
  final _changes = StreamController<bool>.broadcast();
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

  @override
  Future<void> signOut() async {
    signOutCalls++;
    _hasSession = false;
    _changes.add(false);
  }

  Future<void> dispose() => _changes.close();
}
