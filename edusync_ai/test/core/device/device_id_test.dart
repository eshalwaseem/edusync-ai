import 'dart:math';

import 'package:edusync_ai/core/device/device_id.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a new id is 32 hex characters the backend accepts', () {
    final id = DeviceId.generate(Random(1));
    expect(id, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(DeviceId.isValid(id), isTrue);
  });

  test('ids are random', () {
    expect(DeviceId.generate(), isNot(DeviceId.generate()));
  });

  test('the same id is used on every launch', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await DeviceId.load();
    final second = await DeviceId.load();
    expect(second, first);
  });

  test('a damaged stored id is replaced', () async {
    SharedPreferences.setMockInitialValues({DeviceId.storageKey: 'bad id!'});
    final id = await DeviceId.load();
    expect(DeviceId.isValid(id), isTrue);
    expect(id, isNot('bad id!'));
  });
}
