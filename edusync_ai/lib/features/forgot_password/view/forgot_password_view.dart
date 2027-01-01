import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/models/form_status.dart';
import '../../auth/widgets/widgets.dart';
import '../cubit/forgot_password_cubit.dart';

class ForgotPasswordView extends StatelessWidget {
  const ForgotPasswordView({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ForgotPasswordCubit>();

    return BlocConsumer<ForgotPasswordCubit, ForgotPasswordState>(
      listenWhen: (prev, next) =>
          prev.status != next.status &&
          next.status == FormStatus.failure &&
          next.message != null,
      listener: (context, state) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(state.message!)));
      },
      builder: (context, state) {
        final submitting = state.status == FormStatus.submitting;
        if (state.status == FormStatus.success) {
          return Scaffold(
            appBar: AppBar(),
            body: AuthFormLayout(
              title: 'Check your email',
              subtitle: state.message ?? ForgotPasswordCubit.sent,
              children: [
                FilledButton(
                  key: const Key('forgot_backToSignIn'),
                  onPressed: () => context.go(Routes.login),
                  child: const Text('Back to sign in'),
                ),
              ],
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(),
          body: AuthFormLayout(
            title: 'Reset your password',
            subtitle: 'We will email you a link to choose a new password.',
            children: [
              TextFormField(
                key: const Key('forgot_email'),
                onChanged: cubit.emailChanged,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: appInputDecoration(label: 'Email')
                    .copyWith(errorText: state.emailError),
                onFieldSubmitted: (_) => cubit.submit(),
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton(
                onPressed: submitting ? null : cubit.submit,
                child: const Text('Send reset link'),
              ),
            ],
          ),
        );
      },
    );
  }
}
