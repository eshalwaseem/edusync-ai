import 'package:flutter_test/flutter_test.dart';
import '../../helpers/fake_auth_gateway.dart';

void main() {
  late FakeAuthGateway authGateway;

  setUp(() {
    authGateway = FakeAuthGateway();
  });

  test('Login succeeds with valid credentials', () async {
    final result = await authGateway.login(
      email: 'test@example.com',
      password: '123456',
    );

    expect(result, true);
    expect(authGateway.loggedIn, true);
  });

  test('Login fails with invalid credentials', () async {
    final result = await authGateway.login(
      email: 'wrong@example.com',
      password: 'wrong',
    );

    expect(result, false);
    expect(authGateway.loggedIn, false);
  });

  test('Logout changes login status to false', () async {
    await authGateway.login(
      email: 'test@example.com',
      password: '123456',
    );

    await authGateway.logout();

    expect(await authGateway.isLoggedIn(), false);
  });
}