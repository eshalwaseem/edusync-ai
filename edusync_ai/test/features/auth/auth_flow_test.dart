// AUTH-T1, AUTH-T2: the whole app, from sign-in or a reset link to the screen the user sees.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:edusync_ai/app.dart';
import 'package:edusync_ai/core/network/api_client.dart';
import 'package:edusync_ai/features/auth/bloc/auth_bloc.dart';
import 'package:edusync_ai/features/auth/data/auth_gateway.dart';
import 'package:edusync_ai/features/change_password/view/view.dart';
import 'package:edusync_ai/features/dashboard/view/view.dart';
import 'package:edusync_ai/features/forgot_password/view/view.dart';
import 'package:edusync_ai/features/login/view/view.dart';
import 'package:edusync_ai/features/reset_password/view/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_auth_gateway.dart';
import '../../helpers/fakes.dart';

/// The eduSync AI backend, as far as these flows need it.
class _Backend implements HttpClientAdapter {
  String role = 'student';
  bool mustChangePassword = false;
  final passwordChanges = <Object?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body) = switch ('${options.method} ${options.path}') {
      'GET universities/lookup' => (200, {'code': 'DSU', 'name': 'DHA Suffa University'}),
      'GET me' => (200, meJson(role: role, mustChangePassword: mustChangePassword)),
      'POST me/password' => _change(options.data),
      _ => (404, {'code': 'not_found', 'message': 'Not found.'}),
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  (int, Map<String, dynamic>) _change(Object? data) {
    passwordChanges.add(data);
    mustChangePassword = false;
    return (200, {});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Backend backend;
  late FakeAuthGateway gateway;

  /// Not pumpAndSettle: the splash screen's spinner never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(WidgetTester tester, {bool savedSession = false}) async {
    gateway = FakeAuthGateway(hasSession: savedSession);
    addTearDown(gateway.dispose);
    await tester.pumpWidget(
      EduSyncApp(
        authGateway: gateway,
        apiClient: ApiClient(
          baseUrl: 'http://api.test/',
          tokenProvider: gateway.accessToken,
          dio: Dio(BaseOptions(baseUrl: 'http://api.test/'))
            ..httpClientAdapter = backend,
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('login_email')), 'student@dsu.edu.pk');
    await tester.enterText(find.byKey(const Key('login_password')), 'any-password');
    await tap(tester, find.widgetWithText(FilledButton, 'Sign in as Student'));
  }

  setUp(() => backend = _Backend());

  for (final (role, home) in [
    ('student', StudentHomePage),
    ('teacher', TeacherHomePage),
    ('university_admin', AdminHomePage),
  ]) {
    testWidgets('a $role sees their own home screen, whatever was chosen at login (AC-AUTH-1)',
        (tester) async {
      backend.role = role;
      await start(tester);
      await signIn(tester); // always with "Student" selected
      expect(find.byType(home), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
    });
  }

  testWidgets('a saved session opens the home screen without a login (AC-AUTH-5)',
      (tester) async {
    await start(tester, savedSession: true);
    expect(find.byType(StudentHomePage), findsOneWidget);
    expect(gateway.signInCalls, 0);
  });

  testWidgets('a session that ends returns to login and says so (AC-AUTH-5)',
      (tester) async {
    await start(tester, savedSession: true);
    gateway.endSession();
    await settle(tester);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text(AuthBloc.sessionEnded), findsOneWidget);
  });

  testWidgets('first login: only the change screen until a new password is saved (AC-AUTH-3)',
      (tester) async {
    backend.mustChangePassword = true;
    await start(tester);
    await signIn(tester);
    expect(find.byType(ChangePasswordPage), findsOneWidget);
    expect(find.byType(StudentHomePage), findsNothing);

    final save = find.widgetWithText(FilledButton, 'Save password');
    await tap(tester, save); // nothing filled in
    expect(backend.passwordChanges, isEmpty);
    expect(find.byType(ChangePasswordPage), findsOneWidget);

    for (final (field, value) in [
      ('current', 'Temporary-Pass-1'),
      ('new', 'My-Own-Password-1'),
      ('confirm', 'My-Own-Password-1'),
    ]) {
      await tester.enterText(find.byKey(Key('change_${field}Password')), value);
    }
    await tap(tester, save);

    expect(backend.passwordChanges.single, {
      'current_password': 'Temporary-Pass-1',
      'new_password': 'My-Own-Password-1',
    });
    expect(find.byType(StudentHomePage), findsOneWidget);
  });

  testWidgets('a valid reset link: choose a password, then sign in again (AC-AUTH-4)',
      (tester) async {
    await start(tester);
    gateway.openResetLink(ResetLink.opened);
    await settle(tester);
    expect(find.byType(ResetPasswordPage), findsOneWidget);

    await tester.enterText(find.byKey(const Key('reset_newPassword')), 'My-Own-Password-1');
    await tester.enterText(
      find.byKey(const Key('reset_confirmPassword')),
      'My-Own-Password-1',
    );
    await tap(tester, find.byKey(const Key('reset_save')));

    expect(gateway.newPasswords, ['My-Own-Password-1']);
    expect(gateway.signOutCalls, 1);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text(AuthBloc.passwordResetDone), findsOneWidget);
  });

  testWidgets('an expired or used link says so and offers a new request (AC-AUTH-4)',
      (tester) async {
    await start(tester);
    gateway.openResetLink(ResetLink.invalid);
    await settle(tester);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text(AuthBloc.resetLinkInvalid), findsOneWidget);

    await tap(tester, find.text('Forgot password?'));
    expect(find.byType(ForgotPasswordPage), findsOneWidget);
  });
}
