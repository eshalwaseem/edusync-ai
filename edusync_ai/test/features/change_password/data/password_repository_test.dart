import 'package:edusync_ai/features/change_password/data/password_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('passes the temporary and the new password on unchanged', () async {
    final calls = <(String, String)>[];
    final repository = PasswordRepository(
      change: (current, next) async => calls.add((current, next)),
    );

    await repository.change(currentPassword: ' temp ', newPassword: ' new pass ');

    expect(calls.single, (' temp ', ' new pass '));
  });
}
