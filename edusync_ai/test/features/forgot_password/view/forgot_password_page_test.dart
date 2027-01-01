import 'package:edusync_ai/core/router/routes.dart';
import 'package:edusync_ai/features/auth/bloc/auth_bloc.dart';
import 'package:edusync_ai/features/auth/data/auth_gateway.dart';
import 'package:edusync_ai/features/forgot_password/view/view.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/fake_auth_gateway.dart';
import '../../../helpers/fakes.dart';

void main() {
  testWidgets(
      'a reset link that no longer works, opened from "Check your email", '
      'goes to the login screen', (tester) async {
    final gateway = FakeAuthGateway();
    final auth = AuthBloc(
      gateway: gateway,
      profiles: FakeProfiles().repository,
      universities: FakeUniversities().repository,
    );
    addTearDown(auth.close);
    addTearDown(gateway.dispose);

    final router = GoRouter(
      initialLocation: Routes.forgotPassword,
      routes: [
        GoRoute(
          path: Routes.forgotPassword,
          builder: (context, state) => const ForgotPasswordPage(),
        ),
        GoRoute(
          path: Routes.login,
          builder: (context, state) => const Text('login screen'),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      RepositoryProvider<AuthGateway>.value(
        value: gateway,
        child: BlocProvider.value(
          value: auth,
          child: MaterialApp.router(routerConfig: router),
        ),
      ),
    );
    expect(find.text('login screen'), findsNothing);

    gateway.openResetLink(ResetLink.invalid);
    await tester.pumpAndSettle();

    expect(find.text('login screen'), findsOneWidget);
    expect(auth.state.message, AuthBloc.resetLinkInvalid);
  });
}
