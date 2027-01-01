import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/navigation/role_navigation.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/models/form_status.dart';
import '../../../shared/widgets/widgets.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../auth/models/user_role.dart';
import '../../dashboard/widgets/home_widgets.dart';
import '../cubit/edit_profile_cubit.dart';
import '../cubit/profile_cubit.dart';
import '../data/profile_repository.dart';
import '../models/user_profile.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final profile = context.select<ProfileCubit, UserProfile?>(
      (cubit) => cubit.state.profile,
    );
    final role = UserRole.fromApi(profile?.role);
    return Scaffold(
      appBar: AppBar(title: const Text('My profile')),
      bottomNavigationBar: role == null
          ? null
          : RoleBottomBar(role: role, current: profileTabId),
      body: profile == null
          ? const LoadingStateView()
          : BlocProvider(
              create: (context) => EditProfileCubit(
                context.read<ProfileRepository>(),
                profile: profile,
              ),
              child: ProfileView(profile: profile),
            ),
    );
  }
}

class ProfileView extends StatelessWidget {
  const ProfileView({super.key, required this.profile});

  final UserProfile profile;

  static String roleLabel(String role) => switch (role) {
        'student' => 'Student',
        'teacher' => 'Teacher',
        'university_admin' => 'University administrator',
        _ => role,
      };

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<EditProfileCubit>();
    final university = profile.university;

    return BlocConsumer<EditProfileCubit, EditProfileState>(
      listenWhen: (prev, next) =>
          prev.status != next.status && next.message != null,
      listener: (context, state) {
        if (state.status == FormStatus.success) {
          context.read<ProfileCubit>().updated(
                context.read<ProfileRepository>().cached ?? profile,
              );
        }
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(state.message!)));
      },
      builder: (context, state) {
        final saving = state.status == FormStatus.submitting;
        return SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: AppSpacing.contentMaxWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ReadOnly(
                      key: const Key('profile_email'),
                      label: 'Email',
                      value: profile.email,
                    ),
                    _ReadOnly(
                      key: const Key('profile_role'),
                      label: 'Role',
                      value: roleLabel(profile.role),
                    ),
                    _ReadOnly(
                      key: const Key('profile_university'),
                      label: 'University',
                      value: university == null
                          ? '—'
                          : '${university.name} (${university.code})',
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Your email, role and university are set by your '
                      'university and cannot be changed here.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    TextFormField(
                      key: const Key('profile_fullName'),
                      initialValue: state.fullName,
                      onChanged: cubit.fullNameChanged,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.name],
                      decoration: appInputDecoration(label: 'Display name')
                          .copyWith(errorText: state.fullNameError),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      key: const Key('profile_phone'),
                      initialValue: state.phone,
                      onChanged: cubit.phoneChanged,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      onFieldSubmitted: (_) => cubit.save(),
                      decoration: appInputDecoration(
                        label: 'Phone number (optional)',
                        hint: '+92 300 1234567',
                        helper: 'Leave empty to remove it.',
                      ).copyWith(errorText: state.phoneError),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    FilledButton(
                      key: const Key('profile_save'),
                      onPressed: saving ? null : cubit.save,
                      child: Text(saving ? 'Saving…' : 'Save'),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      key: const Key('profile_sign_out'),
                      icon: const Icon(Icons.logout),
                      label: const Text('Sign out'),
                      onPressed: () => context
                          .read<AuthBloc>()
                          .add(const AuthSignOutRequested()),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ReadOnly extends StatelessWidget {
  const _ReadOnly({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          const SizedBox(height: 2),
          Text(value, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}
