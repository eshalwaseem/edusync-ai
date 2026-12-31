import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app.dart';
import '../../features/auth/data/auth_gateway.dart';
import '../device/device_id.dart';
import '../network/api_client.dart';
import 'config_error_app.dart';
import 'env.dart';

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  final problems = AppEnv.validate();
  if (problems.isNotEmpty) {
    runApp(ConfigErrorApp(problems: problems));
    return;
  }

  await Supabase.initialize(
    url: AppEnv.supabaseUrl,
    publishableKey: AppEnv.supabaseAnonKey,
  );

  final deviceId = await DeviceId.load();
  // Sign-in goes through the backend (AUTH-08); no token exists yet.
  final signInApi = ApiClient(
    baseUrl: AppEnv.apiV1,
    tokenProvider: () async => null,
    deviceId: deviceId,
  );

  runApp(
    EduSyncApp(
      authGateway: SupabaseAuthGateway(
        Supabase.instance.client,
        signIn: signInApiFrom(signInApi),
      ),
      deviceId: deviceId,
    ),
  );
}
