enum AppFlavor { dev, staging, prod }

abstract final class AppEnv {
  static const String _flavorName =
      String.fromEnvironment('APP_ENV', defaultValue: 'dev');
  static const String apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  static AppFlavor get flavor => AppFlavor.values.firstWhere(
        (f) => f.name == _flavorName,
        orElse: () => AppFlavor.dev,
      );


  static String get apiV1 => apiV1From(apiBaseUrl);

  static List<String> validate() => validateEnvValues(
        flavorName: _flavorName,
        apiBaseUrl: apiBaseUrl,
        supabaseUrl: supabaseUrl,
        supabaseAnonKey: supabaseAnonKey,
      );
}

String apiV1From(String baseUrl) {
  final trimmed =
      baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
  return '$trimmed/api/v1/';
}

List<String> validateEnvValues({
  required String flavorName,
  required String apiBaseUrl,
  required String supabaseUrl,
  required String supabaseAnonKey,
}) {
  final problems = <String>[];
  final knownFlavor = AppFlavor.values.any((f) => f.name == flavorName);
  if (!knownFlavor) {
    problems.add('APP_ENV must be dev, staging or prod (got "$flavorName").');
  }
  if (apiBaseUrl.isEmpty) problems.add('API_BASE_URL is missing.');
  if (supabaseUrl.isEmpty) problems.add('SUPABASE_URL is missing.');
  if (supabaseAnonKey.isEmpty) problems.add('SUPABASE_ANON_KEY is missing.');

  // Outside development every connection must use HTTPS (NFR-009).
  final isDev = flavorName == AppFlavor.dev.name;
  if (knownFlavor && !isDev) {
    if (apiBaseUrl.isNotEmpty && !apiBaseUrl.startsWith('https://')) {
      problems.add('API_BASE_URL must use https:// outside dev (NFR-009).');
    }
    if (supabaseUrl.isNotEmpty && !supabaseUrl.startsWith('https://')) {
      problems.add('SUPABASE_URL must use https:// outside dev (NFR-009).');
    }
  }
  return problems;
}

/// Minimal config used by the S1-07 auth skeleton tests.
class Env {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api.example.com',
  );

  static const bool isProduction = bool.fromEnvironment(
    'PRODUCTION',
    defaultValue: false,
  );
}
