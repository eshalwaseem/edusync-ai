import '../../../core/network/api_client.dart';

typedef PasswordChanger = Future<void> Function(
  String currentPassword,
  String newPassword,
);

class PasswordRepository {
  PasswordRepository({required this._change});

  factory PasswordRepository.fromApi(ApiClient api) => PasswordRepository(
        change: (current, next) => api.postJson(
          'me/password',
          body: {'current_password': current, 'new_password': next},
        ),
      );

  final PasswordChanger _change;

  Future<void> change({
    required String currentPassword,
    required String newPassword,
  }) =>
      _change(currentPassword, newPassword);
}
