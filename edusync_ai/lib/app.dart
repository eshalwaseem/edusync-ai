import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/config/env.dart';
import 'core/network/api_client.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/cubit/theme_cubit.dart';
import 'features/auth/bloc/auth_bloc.dart';
import 'features/auth/data/auth_gateway.dart';
import 'features/auth/data/university_repository.dart';
import 'features/change_password/data/password_repository.dart';
import 'features/dashboard/data/dashboard_repository.dart';
import 'features/profile/cubit/profile_cubit.dart';
import 'features/profile/data/profile_repository.dart';


class EduSyncApp extends StatefulWidget {
  const EduSyncApp({
    super.key,
    required this.authGateway,
    this.apiClient,
    this.deviceId,
  });

  final AuthGateway authGateway;

  final ApiClient? apiClient;

  final String? deviceId;

  @override
  State<EduSyncApp> createState() => _EduSyncAppState();
}

class _EduSyncAppState extends State<EduSyncApp> {
  late final ApiClient _api = widget.apiClient ??
      ApiClient(
        baseUrl: AppEnv.apiV1,
        tokenProvider: widget.authGateway.accessToken,
        deviceId: widget.deviceId,
        refreshToken: widget.authGateway.refreshAccessToken,
        onSessionRejected: widget.authGateway.signOut,
        onAccessDenied: widget.authGateway.signOut,
        onForbidden: () => _auth.add(const AuthProfileRefreshRequested()),
      );
  late final ProfileRepository _profiles = ProfileRepository.fromApi(_api);
  late final UniversityRepository _universities =
      UniversityRepository.fromApi(_api);
  late final PasswordRepository _passwords = PasswordRepository.fromApi(_api);
  late final DashboardRepository _dashboards = DashboardRepository.fromApi(_api);
  late final AuthBloc _auth = AuthBloc(
    gateway: widget.authGateway,
    profiles: _profiles,
    universities: _universities,
  );
  late final ProfileCubit _profile = ProfileCubit(_profiles);
  late final ThemeCubit _theme = ThemeCubit();
  late final AppRouter _router = AppRouter(_auth);

  @override
  void dispose() {
    _router.dispose();
    unawaited(_auth.close());
    unawaited(_profile.close());
    unawaited(_theme.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final flavor = AppEnv.flavor;

    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AuthGateway>.value(value: widget.authGateway),
        RepositoryProvider<ApiClient>.value(value: _api),
        RepositoryProvider<ProfileRepository>.value(value: _profiles),
        RepositoryProvider<DashboardRepository>.value(value: _dashboards),
        RepositoryProvider<UniversityRepository>.value(value: _universities),
        RepositoryProvider<PasswordRepository>.value(value: _passwords),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: _auth),
          BlocProvider<ProfileCubit>.value(value: _profile),
          BlocProvider<ThemeCubit>.value(value: _theme),
        ],

        child: BlocListener<AuthBloc, AuthState>(
          listenWhen: (prev, next) =>
              prev.profileLoaded != next.profileLoaded ||
              prev.status != next.status ||
              prev.role != next.role,
          listener: (context, auth) {
            if (auth.profileLoaded) {
              unawaited(_profile.load());
            } else if (auth.status == AuthStatus.unauthenticated) {
              _profile.clear();
            }
          },
          child: BlocBuilder<ThemeCubit, ThemeMode>(
            builder: (context, themeMode) => MaterialApp.router(
              title: 'eduSync AI',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: themeMode,
              routerConfig: _router.router,

              builder: (context, child) {
                final content = child ?? const SizedBox.shrink();
                if (flavor == AppFlavor.prod) return content;
                return Banner(
                  message: flavor.name.toUpperCase(),
                  location: BannerLocation.topEnd,
                  child: content,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
