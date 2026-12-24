import 'package:edusync_ai/core/config/env.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('validateEnvValues', () {
    test('a complete dev configuration has no problems', () {
      expect(
        validateEnvValues(
          flavorName: 'dev',
          apiBaseUrl: 'http://10.0.2.2:8000',
          supabaseUrl: 'https://abc.supabase.co',
          supabaseAnonKey: 'anon',
        ),
        isEmpty,
      );
    });

    test('missing values are reported', () {
      final problems = validateEnvValues(
        flavorName: 'dev',
        apiBaseUrl: '',
        supabaseUrl: '',
        supabaseAnonKey: '',
      );
      expect(problems, hasLength(3));
    });

    test('staging and prod require HTTPS (NFR-009)', () {
      final problems = validateEnvValues(
        flavorName: 'prod',
        apiBaseUrl: 'http://api.example.com',
        supabaseUrl: 'https://abc.supabase.co',
        supabaseAnonKey: 'anon',
      );
      expect(problems.single, contains('https://'));
    });

    test('an unknown flavor is reported', () {
      final problems = validateEnvValues(
        flavorName: 'qa',
        apiBaseUrl: 'https://api.example.com',
        supabaseUrl: 'https://abc.supabase.co',
        supabaseAnonKey: 'anon',
      );
      expect(problems.single, contains('APP_ENV'));
    });
  });

  test('apiV1From always ends in /api/v1/', () {
    expect(apiV1From('https://api.example.com'), 'https://api.example.com/api/v1/');
    expect(apiV1From('https://api.example.com/'), 'https://api.example.com/api/v1/');
  });
}
