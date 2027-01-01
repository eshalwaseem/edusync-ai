import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SecureSessionStorage extends LocalStorage {
  SecureSessionStorage({
    required this.persistSessionKey,
    FlutterSecureStorage? storage,
  }) : _storage = storage ?? defaultStorage;

  static String keyFor(String supabaseUrl) =>
      'sb-${Uri.parse(supabaseUrl).host.split('.').first}-auth-token';

  static const installedKey = 'edusync.installed';

  static const defaultStorage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  final String persistSessionKey;
  final FlutterSecureStorage _storage;

  @override
  Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();

    if (preferences.getBool(installedKey) != true) {
      await removePersistedSession();
      await preferences.setBool(installedKey, true);
    }

    final legacy = preferences.getString(persistSessionKey);
    if (legacy != null) {
      if (await _read() == null) {
        await _storage.write(key: persistSessionKey, value: legacy);
      }
      await preferences.remove(persistSessionKey);
    }
  }

  @override
  Future<bool> hasAccessToken() async => await _read() != null;

  @override
  Future<String?> accessToken() => _read();

  @override
  Future<void> persistSession(String persistSessionString) =>
      _storage.write(key: persistSessionKey, value: persistSessionString);

  @override
  Future<void> removePersistedSession() async {
    try {
      await _storage.delete(key: persistSessionKey);
    } on PlatformException {
      return;
    }
  }

  Future<String?> _read() async {
    try {
      return await _storage.read(key: persistSessionKey);
    } on PlatformException {
      await removePersistedSession();
      return null;
    }
  }
}
