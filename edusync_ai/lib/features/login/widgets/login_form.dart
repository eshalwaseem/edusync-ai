import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../cubit/login_cubit.dart';
import 'login_field.dart';
import 'role_selector.dart';

class LoginForm extends StatelessWidget {
  const LoginForm({super.key});

  void _submit(BuildContext context) {
    final login = context.read<LoginCubit>();
    if (!login.validate()) return;
    final form = login.state;
    context.read<AuthBloc>().add(
          AuthSignInRequested(
            email: form.email,
            password: form.password,
            universityCode: form.normalizedCode,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final login = context.read<LoginCubit>();
    final form = context.watch<LoginCubit>().state;
    final isSigningIn =
        context.select<AuthBloc, bool>((auth) => auth.state.isSigningIn);
    final authMessage =
        context.select<AuthBloc, String?>((auth) => auth.state.message);
    final authNotice =
        context.select<AuthBloc, String?>((auth) => auth.state.notice);

    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LoginFieldLabel('Sign in as'),
          const SizedBox(height: 6),
          RoleSelector(value: form.selectedRole, onChanged: login.roleSelected),
          const SizedBox(height: 14),
          const LoginFieldLabel(
            'University code',
            trailing: Text(
              'Optional with email domain',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 6),
          TextFormField(
            key: const Key('login_universityCode'),
            onChanged: login.universityCodeChanged,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.next,
            decoration: loginFieldDecoration(hint: 'e.g. DSU'),
          ),
          const SizedBox(height: 4),
          Text(
            form.normalizedCode.isEmpty
                ? 'Leave empty to use your email domain.'
                : 'Your university is checked when you sign in.',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          const LoginFieldLabel('Institutional email'),
          const SizedBox(height: 6),
          TextFormField(
            key: const Key('login_email'),
            onChanged: login.emailChanged,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            decoration: loginFieldDecoration(
              hint: 'you@university.edu.pk',
              prefixIcon: Icons.mail_outline,
              errorText: form.emailError,
            ),
          ),
          const SizedBox(height: 14),
          LoginFieldLabel(
            'Password',
            trailing: TextButton(
              onPressed: () => context.push(Routes.forgotPassword),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Forgot password?',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 6),
          TextFormField(
            key: const Key('login_password'),
            onChanged: login.passwordChanged,
            obscureText: form.obscurePassword,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            onFieldSubmitted: (_) => _submit(context),
            decoration: loginFieldDecoration(
              hint: 'Your password',
              prefixIcon: Icons.lock_outline,
              errorText: form.passwordError,
              suffix: IconButton(
                tooltip:
                    form.obscurePassword ? 'Show password' : 'Hide password',
                color: AppColors.textMuted,
                icon: Icon(
                  form.obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: login.togglePasswordVisibility,
              ),
            ),
          ),
          if (authMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              authMessage,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (authNotice != null && authMessage == null) ...[
            const SizedBox(height: 10),
            Text(
              authNotice,
              key: const Key('login_notice'),
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: isSigningIn ? null : () => _submit(context),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.7),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: isSigningIn
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Sign in as ${roleLabel(form.selectedRole)}'),
                        const SizedBox(width: 10),
                        const Icon(Icons.arrow_forward, size: 22),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
