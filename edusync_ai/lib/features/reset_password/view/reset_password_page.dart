import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../auth/data/auth_gateway.dart';
import '../cubit/reset_password_cubit.dart';
import 'reset_password_view.dart';

class ResetPasswordPage extends StatelessWidget {
  const ResetPasswordPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ResetPasswordCubit(context.read<AuthGateway>()),
      child: const ResetPasswordView(),
    );
  }
}
