import 'package:edusync_ai/features/auth/utils/auth_validators.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('new password rule (team decision, 1 Jan 2027)', () {
    test('accepts passwords with all four kinds of character', () {
      for (final password in [
        'Passw0rd!',
        'My-Own-Password-2027',
        'a1B@aaaa',
        'Temp-Pass-9x!Q',
      ]) {
        expect(AuthValidators.newPassword(password), isNull, reason: password);
      }
    });

    test('asks for a password and for 8 characters first', () {
      expect(AuthValidators.newPassword(''), 'Enter a new password.');
      expect(AuthValidators.newPassword('Pa1!'), 'Use at least 8 characters.');
    });

    test('says exactly what is missing', () {
      expect(
        AuthValidators.newPassword('password1!'),
        'Add an uppercase letter.',
      );
      expect(
        AuthValidators.newPassword('PASSWORD1!'),
        'Add a lowercase letter.',
      );
      expect(AuthValidators.newPassword('Password!!'), 'Add a number.');
      expect(
        AuthValidators.newPassword('Password11'),
        'Add a special character.',
      );
      expect(
        AuthValidators.newPassword('password'),
        'Add an uppercase letter, a number and a special character.',
      );
    });

    test('letters outside A-Z and spaces are not special characters', () {
      expect(
        AuthValidators.newPassword('Pässwörd1'),
        'Add a special character.',
      );
      expect(
        AuthValidators.newPassword('Password1 '),
        'Add a special character.',
      );
    });

    test('the hint names every requirement', () {
      expect(AuthValidators.passwordHint, contains('8 characters'));
      expect(AuthValidators.passwordHint, contains('A–Z'));
      expect(AuthValidators.passwordHint, contains('a–z'));
      expect(AuthValidators.passwordHint, contains('0–9'));
      expect(AuthValidators.passwordHint, contains('symbol'));
    });
  });
}
