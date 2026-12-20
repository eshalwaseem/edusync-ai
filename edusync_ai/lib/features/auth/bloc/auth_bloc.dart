import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/network/api_error.dart';
import '../../profile/data/profile_repository.dart';
import '../data/auth_gateway.dart';
import '../models/user_role.dart';

part 'auth_event.dart';
part 'auth_state.dart';


class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc({
    required AuthGateway gateway,
    required ProfileRepository profiles,
  })  : _gateway = gateway,
        _profiles = profiles,
        super(
          gateway.hasSession
              ? const AuthState.authenticated()
              : const AuthState.unauthenticated(),
        ) {
    on<AuthSignInRequested>(_onSignInRequested);
    on<AuthSignOutRequested>(_onSignOutRequested);
    on<AuthPasswordChanged>(_onPasswordChanged);
    on<_AuthSessionChanged>(_onSessionChanged);
    on<_AuthProfileRequested>(_onProfileRequested);

    _subscription = gateway.sessionChanges
        .listen((hasSession) => add(_AuthSessionChanged(hasSession)));
    // Session restored after an app restart (FR-009): load the profile.
    if (gateway.hasSession) add(const _AuthProfileRequested());
  }

  final AuthGateway _gateway;
  final ProfileRepository _profiles;
  StreamSubscription<bool>? _subscription;

  static const genericError =
      'We could not sign you in. Check your details and try again.';

  Future<void> _onSignInRequested(
    AuthSignInRequested event,
    Emitter<AuthState> emit,
  ) async {
    if (state.isSigningIn || state.status == AuthStatus.authenticated) return;
    emit(const AuthState.unauthenticated(isSigningIn: true));
    try {

      await _gateway.signInWithPassword(
        email: event.email.trim(),
        password: event.password,
      );
    } on SignInFailure {
      emit(const AuthState.unauthenticated(message: genericError));
    }
  }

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
      emit(AuthState.authenticated(role: state.role));
    }
  }

  Future<void> _signOutWith(Emitter<AuthState> emit, String? message) async {
    _profiles.clear();
    await _gateway.signOut();
    emit(AuthState.unauthenticated(message: message));
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
