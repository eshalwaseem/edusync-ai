import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/change_password_cubit.dart';
import '../data/password_repository.dart';
import 'change_password_view.dart';


class ChangePasswordPage extends StatelessWidget {
  const ChangePasswordPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) =>
          ChangePasswordCubit(context.read<PasswordRepository>()),
      child: const ChangePasswordView(),
    );
  }
}
