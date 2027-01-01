abstract final class AuthValidators {
  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter your university email.';
    if (!_email.hasMatch(v)) return 'Enter a valid email address.';
    return null;
  }

  static String? requiredField(String? value, String message) =>
      (value == null || value.isEmpty) ? message : null;

  static const passwordHint =
      'At least 8 characters with A–Z, a–z, 0–9 and a symbol (! @ # \$ …).';

  static const _symbols = r'''!@#$%^&*()_+-=[]{};'\:"|<>?,./`~''';

  static String? newPassword(String? value) {
    if (value == null || value.isEmpty) return 'Enter a new password.';
    if (value.length < 8) return 'Use at least 8 characters.';
    final missing = [
      if (!value.contains(RegExp('[A-Z]'))) 'an uppercase letter',
      if (!value.contains(RegExp('[a-z]'))) 'a lowercase letter',
      if (!value.contains(RegExp('[0-9]'))) 'a number',
      if (!value.split('').any(_symbols.contains)) 'a special character',
    ];
    if (missing.isEmpty) return null;
    return 'Add ${_listOf(missing)}.';
  }

  static String _listOf(List<String> items) => items.length == 1
      ? items.single
      : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
}
