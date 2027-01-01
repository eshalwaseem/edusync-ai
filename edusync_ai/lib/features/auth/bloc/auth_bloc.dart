import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/network/api_error.dart';
import '../../profile/data/profile_repository.dart';
import '../data/auth_gateway.dart';
import '../data/university_repository.dart';
import '../models/user_role.dart';

part 'auth_event.dart';
part 'auth_state.dart';


class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc({
    required AuthGateway gateway,
    required this._profiles,
    required this._universities,
  })  : _gateway = gateway,
        super(
          gateway.hasSession
              ? const AuthState.authenticated()
              : const AuthState.unauthenticated(),
        ) {
    on<AuthSignInRequested>(_onSignInRequested);
    on<AuthSignOutRequested>(_onSignOutRequested);
    on<AuthPasswordChanged>(_onPasswordChanged);
    on<AuthNewPasswordSaved>(_onNewPasswordSaved);
    on<AuthProfileRetried>(_onProfileRetried);
    on<AuthProfileRefreshRequested>(_onProfileRefreshRequested);
    on<_AuthSessionChanged>(_onSessionChanged);
    on<_AuthProfileRequested>(_onProfileRequested);
    on<_AuthResetLinkReceived>(_onResetLinkReceived);

    _subscription = gateway.sessionChanges
        .listen((hasSession) => add(_AuthSessionChanged(hasSession)));
    _resetLinks = gateway.resetLinks
        .listen((link) => add(_AuthResetLinkReceived(link)));
    if (gateway.hasSession) add(const _AuthProfileRequested());
  }

  final AuthGateway _gateway;
  final ProfileRepository _profiles;
  final UniversityRepository _universities;
  StreamSubscription<bool>? _subscription;
  StreamSubscription<ResetLink>? _resetLinks;

  bool _signingOut = false;

  /// One profile reload at a time, however many requests were refused.
  bool _refreshingProfile = false;

  static const genericError =
      'We could not sign you in. Check your details and try again.';

  static const resetLinkInvalid =
      'This password reset link has expired or was already used. '
      'Tap "Forgot password?" to get a new one.';

  static const passwordResetDone =
      'Your password was changed. Sign in with your new password.';

  static const sessionEnded =
      'Your session has ended. Please sign in again.';

  static const identifyError =
      'We could not identify your university from this email. '
      'Enter your university code.';

  Future<void> _onSignInRequested(
    AuthSignInRequested event,
    Emitter<AuthState> emit,
  ) async {
    if (state.isSigningIn || state.status == AuthStatus.authenticated) return;
    emit(const AuthState.unauthenticated(isSigningIn: true));
    final email = event.email.trim();


    var universityCode = event.universityCode.trim().toUpperCase();
    if (universityCode.isEmpty) {
      try {
        final university = await _universities.findByEmail(email);
        if (university == null) {
          emit(const AuthState.unauthenticated(message: identifyError));
          return;
        }
        universityCode = university.code;
      } on ApiError catch (error) {
        emit(AuthState.unauthenticated(message: _messageFor(error)));
        return;
      }
    }

    try {
      await _gateway.signInWithPassword(email: email, password: event.password);
    } on SignInFailure catch (failure) {
      emit(AuthState.unauthenticated(message: failure.message ?? genericError));
      return;
    }

    try {
      final profile = await _profiles.fetchMe(universityCode: universityCode);
      final role = UserRole.fromApi(profile.role);
      if (role == null) {
        await _signOutWith(emit, message: genericError);
        return;
      }
      emit(
        AuthState.authenticated(
          role: role,
          mustChangePassword: profile.mustChangePassword,
        ),
      );
    } on ApiError catch (error) {
      await _signOutWith(emit, message: _messageFor(error));
    } on FormatException {
      await _signOutWith(emit, message: genericError);
    }
  }

  static String _messageFor(ApiError error) =>
      const {'timeout', 'network_error'}.contains(error.code)
          ? error.message
          : genericError;

  Future<void> _onSessionChanged(
    _AuthSessionChanged event,
    Emitter<AuthState> emit,
  ) async {
    if (!event.hasSession) {
      _profiles.clear();
      if (_signingOut) return;
      if (state.status == AuthStatus.authenticated) {
        emit(const AuthState.unauthenticated(notice: sessionEnded));
      } else if (state.status != AuthStatus.unauthenticated ||
          state.isSigningIn) {
        emit(const AuthState.unauthenticated());
      }
      return;
    }
    if (state.isSigningIn) return;
    if (state.status == AuthStatus.resettingPassword) return;
    if (state.status != AuthStatus.authenticated) {
      emit(const AuthState.authenticated());
      add(const _AuthProfileRequested());
    }
  }

  Future<void> _onProfileRequested(
    _AuthProfileRequested event,
    Emitter<AuthState> emit,
  ) async {
    try {
      final profile = await _profiles.fetchMe(refresh: true);
      if (state.status != AuthStatus.authenticated) return;
      final role = UserRole.fromApi(profile.role);
      if (role == null) {
        await _signOutWith(emit, message: genericError);
        return;
      }
      emit(
        AuthState.authenticated(
          role: role,
          mustChangePassword: profile.mustChangePassword,
        ),
      );
    } on ApiError catch (error) {
      if (state.status != AuthStatus.authenticated || !_gateway.hasSession) {
        return;
      }
      if (_cannotCheckNow(error)) {
        emit(AuthState.authenticated(profileError: error.message));
      } else if (error.statusCode == 401) {
        await _signOutWith(emit, notice: sessionEnded);
      } else {
        await _signOutWith(emit, message: genericError);
      }
    } on FormatException {
      await _signOutWith(emit, message: genericError);
    }
  }

  static bool _cannotCheckNow(ApiError error) =>
      const {'timeout', 'network_error'}.contains(error.code) ||
      (error.statusCode ?? 0) >= 500;

  Future<void> _onProfileRefreshRequested(
    AuthProfileRefreshRequested event,
    Emitter<AuthState> emit,
  ) async {
    if (!state.profileLoaded || _refreshingProfile) return;
    _refreshingProfile = true;
    try {
      final profile = await _profiles.fetchMe(refresh: true);
      final role = UserRole.fromApi(profile.role);
      if (!state.profileLoaded || role == null) return;
      if (role != state.role ||
          profile.mustChangePassword != state.mustChangePassword) {
        emit(
          AuthState.authenticated(
            role: role,
            mustChangePassword: profile.mustChangePassword,
          ),
        );
      }
    } on Object {
      return;
    } finally {
      _refreshingProfile = false;
    }
  }

  Future<void> _onProfileRetried(
    AuthProfileRetried event,
    Emitter<AuthState> emit,
  ) async {
    if (state.status != AuthStatus.authenticated || state.role != null) return;
    emit(const AuthState.authenticated());
    await _onProfileRequested(const _AuthProfileRequested(), emit);
  }

  Future<void> _onSignOutRequested(
    AuthSignOutRequested event,
    Emitter<AuthState> emit,
  ) =>
      _signOutWith(emit);

  void _onPasswordChanged(AuthPasswordChanged event, Emitter<AuthState> emit) {
    if (state.role != null) {
      _profiles.clear();
      emit(AuthState.authenticated(role: state.role));
    }
  }

  void _onResetLinkReceived(
    _AuthResetLinkReceived event,
    Emitter<AuthState> emit,
  ) {
    switch (event.link) {
      case ResetLink.opened:
        _profiles.clear();
        emit(const AuthState.resettingPassword());
      case ResetLink.invalid:
        if (state.status == AuthStatus.authenticated) return;
        emit(const AuthState.unauthenticated(message: resetLinkInvalid));
    }
  }


  Future<void> _onNewPasswordSaved(
    AuthNewPasswordSaved event,
    Emitter<AuthState> emit,
  ) async {
    await _signOutWith(emit, notice: passwordResetDone);
  }

  Future<void> _signOutQuietly() async {
    try {
      await _gateway.signOut();
    } on Object {
      return;
    }
  }

  Future<void> _signOutWith(
    Emitter<AuthState> emit, {
    String? message,
    String? notice,
  }) async {
    _profiles.clear();
    _signingOut = true;
    await _signOutQuietly();
    emit(AuthState.unauthenticated(message: message, notice: notice));
    _signingOut = false;
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    await _resetLinks?.cancel();
    return super.close();
  }
}
