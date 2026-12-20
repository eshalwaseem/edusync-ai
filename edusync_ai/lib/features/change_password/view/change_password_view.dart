import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/models/form_status.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../auth/widgets/widgets.dart';
import '../cubit/change_password_cubit.dart';

class ChangePasswordView extends StatelessWidget {
  const ChangePasswordView({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ChangePasswordCubit>();

    return BlocConsumer<ChangePasswordCubit, ChangePasswordState>(
      listenWhen: (prev, next) => prev.status != next.status,
      listener: (context, state) {
        if (state.status == FormStatus.success) {
          // Router then sends the user to their role's home screen.
          context.read<AuthBloc>().add(const AuthPasswordChanged());
          return;
        }
        if (state.message != null) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(state.message!)));
        }
      },
      builder: (context, state) {
        final submitting = state.status == FormStatus.submitting;
        return Scaffold(
          appBar: AppBar(
            actions: [
              TextButton(
                onPressed: () =>
                    context.read<AuthBloc>().add(const AuthSignOutRequested()),
                child: const Text('Sign out'),
              ),
            ],
          ),
          body: AuthFormLayout(
            title: 'Choose a new password',
            subtitle: 'Your account was created with a temporary password. '
                'Choose your own password to continue.',
            children: [
              TextFormField(
                key: const Key('change_newPassword'),
                onChanged: cubit.newPasswordChanged,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: appInputDecoration(
                  label: 'New password',
                  helper: 'At least 8 characters.',
                ).copyWith(errorText: state.newPasswordError),
              ),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                key: const Key('change_confirmPassword'),
                onChanged: cubit.confirmPasswordChanged,
                obscureText: true,
                decoration: appInputDecoration(label: 'Confirm password')
                    .copyWith(errorText: state.confirmError),
                onFieldSubmitted: (_) => cubit.submit(),
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton(
                onPressed: submitting ? null : cubit.submit,
                child: const Text('Save password'),
              ),
            ],
          ),
        );
      },
    );
  }
}
