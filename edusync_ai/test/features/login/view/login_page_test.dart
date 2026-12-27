import 'package:edusync_ai/core/theme/app_theme.dart';
import 'package:edusync_ai/features/auth/bloc/auth_bloc.dart';
import 'package:edusync_ai/features/login/view/view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_gateway.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/profiles.dart';

void main() {
  late FakeAuthGateway gateway;

  Widget app() {
    gateway = FakeAuthGateway(signInSucceeds: false);
    return BlocProvider(
      create: (_) => AuthBloc(
        gateway: gateway,
        profiles: fakeProfiles(),
        universities: FakeUniversities().repository,
      ),
      child: MaterialApp(theme: AppTheme.light(), home: const LoginPage()),
    );
  }

  Finder signInButton(String role) =>
      find.widgetWithText(FilledButton, 'Sign in as $role');

  testWidgets('shows the design fields', (tester) async {
    await tester.pumpWidget(app());

    expect(find.text('Sign in to your university'), findsOneWidget);
    expect(find.text('Sign in as'), findsOneWidget);
    expect(find.text('University code'), findsOneWidget);
    expect(find.text('Institutional email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(signInButton('Student'), findsOneWidget);
  });

  testWidgets('choosing a role changes the button label', (tester) async {
    await tester.pumpWidget(app());

    await tester.tap(find.text('Teacher'));
    await tester.pump();

    expect(signInButton('Teacher'), findsOneWidget);
  });

  testWidgets('university code appears as a badge', (tester) async {
    await tester.pumpWidget(app());

    await tester.enterText(find.byKey(const Key('login_universityCode')), 'dsu');
    await tester.pump();

    expect(find.text('DSU'), findsOneWidget);
  });

  testWidgets('empty form shows errors and does not sign in (IF-03)',
      (tester) async {
    await tester.pumpWidget(app());

    await tester.ensureVisible(signInButton('Student'));
    await tester.tap(signInButton('Student'));
    await tester.pump();

    expect(find.text('Enter your university email.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(gateway.signInCalls, 0);
  });

  testWidgets('wrong details show the generic message (FR-004)',
      (tester) async {
    await tester.pumpWidget(app());

    await tester.enterText(
      find.byKey(const Key('login_email')),
      'se231028@dsu.edu.pk',
    );
    await tester.enterText(find.byKey(const Key('login_password')), 'wrong');
    await tester.ensureVisible(signInButton('Student'));
    await tester.tap(signInButton('Student'));
    await tester.pumpAndSettle();

    expect(gateway.signInCalls, 1);
    expect(find.text(AuthBloc.genericError), findsOneWidget);
  });
}
