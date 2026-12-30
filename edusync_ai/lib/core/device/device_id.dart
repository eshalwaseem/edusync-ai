import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

abstract final class DeviceId {
  static const storageKey = 'edusync_device_id';
  static final _valid = RegExp(r'^[A-Za-z0-9_-]{16,128}$');

  static Future<String> load() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(storageKey);
    if (existing != null && isValid(existing)) return existing;
    final id = generate();
    await prefs.setString(storageKey, id);
    return id;
  }

  static String generate([Random? random]) {
    final source = random ?? Random.secure();
    const hex = '0123456789abcdef';
    return List.generate(32, (_) => hex[source.nextInt(16)]).join();
  }

  static bool isValid(String value) => _valid.hasMatch(value);
}
