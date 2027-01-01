import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../shared/models/form_status.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../auth/widgets/widgets.dart';
import '../../auth/utils/auth_validators.dart';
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
              PasswordField(
                key: const Key('change_currentPassword'),
                label: 'Temporary password',
                helper: 'The password your administrator gave you.',
                onChanged: cubit.currentPasswordChanged,
                errorText: state.currentPasswordError,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: AppSpacing.lg),
              PasswordField(
                key: const Key('change_newPassword'),
                label: 'New password',
                helper: '${AuthValidators.passwordHint} '
                    'Not the temporary one.',
                onChanged: cubit.newPasswordChanged,
                errorText: state.newPasswordError,
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: AppSpacing.lg),
              PasswordField(
                key: const Key('change_confirmPassword'),
                label: 'Confirm password',
                onChanged: cubit.confirmPasswordChanged,
                errorText: state.confirmError,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => cubit.submit(),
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
