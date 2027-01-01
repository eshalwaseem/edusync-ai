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

  static const genericError =
      'We could not sign you in. Check your details and try again.';

  static const resetLinkInvalid =
      'This password reset link has expired or was already used. '
      'Tap "Forgot password?" to get a new one.';

  static const passwordResetDone =
      'Your password was changed. Sign in with your new password.';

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
        await _signOutWith(emit, genericError);
        return;
      }
      emit(
        AuthState.authenticated(
          role: role,
          mustChangePassword: profile.mustChangePassword,
        ),
      );
    } on ApiError catch (error) {
      await _signOutWith(emit, _messageFor(error));
    } on FormatException {
      await _signOutWith(emit, genericError);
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
      if (state.status != AuthStatus.unauthenticated || state.isSigningIn) {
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
      final role = UserRole.fromApi(profile.role);
      if (role == null) {
        await _signOutWith(emit, genericError);
        return;
      }
      emit(
        AuthState.authenticated(
          role: role,
          mustChangePassword: profile.mustChangePassword,
        ),
      );
    } on ApiError {
      await _signOutWith(emit, genericError);
    } on FormatException {
      await _signOutWith(emit, genericError);
    }
  }

  Future<void> _onSignOutRequested(
    AuthSignOutRequested event,
    Emitter<AuthState> emit,
  ) =>
      _signOutWith(emit, null);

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
        // Someone already signed in who taps an old link is not disturbed.
        if (state.status == AuthStatus.authenticated) return;
        emit(const AuthState.unauthenticated(message: resetLinkInvalid));
    }
  }


  Future<void> _onNewPasswordSaved(
    AuthNewPasswordSaved event,
    Emitter<AuthState> emit,
  ) async {
    _profiles.clear();
    await _gateway.signOut();
    emit(const AuthState.unauthenticated(notice: passwordResetDone));
  }

  Future<void> _signOutWith(Emitter<AuthState> emit, String? message) async {
    _profiles.clear();
    await _gateway.signOut();
    emit(AuthState.unauthenticated(message: message));
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    await _resetLinks?.cancel();
    return super.close();
  }
}
