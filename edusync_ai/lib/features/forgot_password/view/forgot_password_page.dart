import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../auth/data/auth_gateway.dart';
import '../cubit/forgot_password_cubit.dart';
import 'forgot_password_view.dart';


class ForgotPasswordPage extends StatelessWidget {
  const ForgotPasswordPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ForgotPasswordCubit(context.read<AuthGateway>()),
      child: BlocListener<AuthBloc, AuthState>(
        listenWhen: (previous, current) =>
            previous != current &&
            current.message == AuthBloc.resetLinkInvalid,
        listener: (context, state) => context.go(Routes.login),
        child: const ForgotPasswordView(),
      ),
    );
  }
}
