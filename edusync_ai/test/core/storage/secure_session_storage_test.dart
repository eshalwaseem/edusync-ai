import 'package:edusync_ai/core/storage/secure_session_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'sb-abcd-auth-token';
const _session = '{"access_token":"a","refresh_token":"r"}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FlutterSecureStorage secure;

  SecureSessionStorage storage() =>
      SecureSessionStorage(persistSessionKey: _key, storage: secure);

  void start({
    Map<String, Object> preferences = const {},
    Map<String, String> keychain = const {},
  }) {
    SharedPreferences.setMockInitialValues(preferences);
    FlutterSecureStorage.setMockInitialValues(Map.of(keychain));
    secure = const FlutterSecureStorage();
  }

  test('uses the same key as Supabase', () {
    expect(
      SecureSessionStorage.keyFor('https://abcd.supabase.co'),
      _key,
    );
  });

  test('a saved session is there after a restart (FR-009)', () async {
    start(preferences: {SecureSessionStorage.installedKey: true});
    final first = storage();
    await first.initialize();
    await first.persistSession(_session);

    final afterRestart = storage();
    await afterRestart.initialize();

    expect(await afterRestart.hasAccessToken(), isTrue);
    expect(await afterRestart.accessToken(), _session);
  });

  test('the session is kept in secure storage, not SharedPreferences',
      () async {
    start(preferences: {SecureSessionStorage.installedKey: true});
    final s = storage();
    await s.initialize();
    await s.persistSession(_session);

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(_key), isNull);
    expect(await secure.read(key: _key), _session);
  });

  test('signing out removes the session data (AC-AUTH-5)', () async {
    start(
      preferences: {SecureSessionStorage.installedKey: true},
      keychain: {_key: _session},
    );
    final s = storage();
    await s.initialize();

    await s.removePersistedSession();

    expect(await s.hasAccessToken(), isFalse);
    expect(await secure.read(key: _key), isNull);
  });

  test('a reinstalled app does not sign in as the previous user', () async {
    // iOS keeps Keychain items after the app is deleted; SharedPreferences
    // start empty.
    start(keychain: {_key: _session});
    final s = storage();
    await s.initialize();

    expect(await s.hasAccessToken(), isFalse);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool(SecureSessionStorage.installedKey), isTrue);
  });

  test('a session saved by an older version is moved, not lost', () async {
    start(preferences: {_key: _session});
    final s = storage();
    await s.initialize();

    expect(await s.accessToken(), _session);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(_key), isNull);
  });

  test('other keys in secure storage are left alone', () async {
    start(keychain: {'other': 'value'});
    await storage().initialize();

    expect(await secure.read(key: 'other'), 'value');
  });
}
