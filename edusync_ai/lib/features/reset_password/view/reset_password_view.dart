import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../shared/models/form_status.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../auth/widgets/widgets.dart';
import '../cubit/reset_password_cubit.dart';

class ResetPasswordView extends StatelessWidget {
  const ResetPasswordView({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ResetPasswordCubit>();

    return BlocConsumer<ResetPasswordCubit, ResetPasswordState>(
      listenWhen: (prev, next) => prev.status != next.status,
      listener: (context, state) {
        if (state.status == FormStatus.success) {
          // Signs out; the login screen then says the password was changed.
          context.read<AuthBloc>().add(const AuthNewPasswordSaved());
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
                key: const Key('reset_cancel'),
                onPressed: () =>
                    context.read<AuthBloc>().add(const AuthSignOutRequested()),
                child: const Text('Cancel'),
              ),
            ],
          ),
          body: AuthFormLayout(
            title: 'Choose a new password',
            subtitle: 'Enter a new password for your account.',
            children: [
              PasswordField(
                key: const Key('reset_newPassword'),
                label: 'New password',
                helper: 'At least 8 characters with A–Z, a–z, 0–9 and a symbol '
                    r'(! @ # $ …).',
                onChanged: cubit.newPasswordChanged,
                errorText: state.newPasswordError,
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: AppSpacing.lg),
              PasswordField(
                key: const Key('reset_confirmPassword'),
                label: 'Confirm password',
                onChanged: cubit.confirmPasswordChanged,
                errorText: state.confirmError,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => cubit.submit(),
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton(
                key: const Key('reset_save'),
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
