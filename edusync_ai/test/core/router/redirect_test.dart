import 'package:flutter_test/flutter_test.dart';
import 'package:edusync_ai/core/router/redirect.dart';

void main() {
  group('App Redirect Tests', () {
    test('Logged-out user should be redirected to login', () {
      final result = appRedirect(
        isLoggedIn: false,
        currentLocation: '/home',
      );

      expect(result, '/login');
    });

    test('Logged-in user should be redirected from login to home', () {
      final result = appRedirect(
        isLoggedIn: true,
        currentLocation: '/login',
      );

      expect(result, '/home');
    });

    test('Logged-in user should access home without redirect', () {
      final result = appRedirect(
        isLoggedIn: true,
        currentLocation: '/home',
      );

      expect(result, isNull);
    });

    test('Logged-out user should access login without redirect', () {
      final result = appRedirect(
        isLoggedIn: false,
        currentLocation: '/login',
      );

      expect(result, isNull);
    });
  });
}