import 'package:flutter_test/flutter_test.dart';
import 'package:edusync_ai/core/config/env.dart';

void main() {
  group('Env Configuration Tests', () {
    test('API base URL should not be empty', () {
      expect(Env.apiBaseUrl, isNotEmpty);
    });

    test('Production mode should default to false', () {
      expect(Env.isProduction, false);
    });

    test('API base URL should have a valid HTTPS format', () {
      expect(Env.apiBaseUrl, startsWith('https://'));
    });
  });
}