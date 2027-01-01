import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../auth/models/user_role.dart';
import '../../profile/cubit/profile_cubit.dart';
import '../models/dashboard_data.dart';
import 'dashboard_section.dart';
import 'home_widgets.dart';


class AdminDashboardView extends StatelessWidget {
  const AdminDashboardView({super.key, required this.data});

  final AdminDashboardData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = context.select<ProfileCubit, String>(
      (cubit) => cubit.state.profile?.university?.code ?? '',
    );
    final faculties = data.faculties;

    return ListView(
      key: const Key('admin_dashboard'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        HeroCard(
          key: const Key('admin_hero'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      code.isEmpty ? 'UNIVERSITY' : 'UNIVERSITY: $code',
                      style: codeStyle.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  const Pill(
                    icon: Icons.verified_user_outlined,
                    label: 'Isolated',
                    color: AppColors.success,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                data.universityName,
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: StatTile(
                key: const Key('admin_total_students'),
                label: 'Students',
                value: data.students,
                icon: Icons.groups_outlined,
                iconColor: AppColors.primary,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: StatTile(
                key: const Key('admin_total_teachers'),
                label: 'Teachers',
                value: data.teachers,
                icon: Icons.co_present_outlined,
                iconColor: AppColors.teal,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: StatTile(
                key: const Key('admin_total_courses'),
                label: 'Courses',
                value: data.courses,
                icon: Icons.menu_book_outlined,
                iconColor: AppColors.primary,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: StatTile(
                key: const Key('admin_total_faculties'),
                label: 'Faculties',
                value: faculties.length,
                icon: Icons.account_tree_outlined,
                iconColor: AppColors.teal,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: ActionTile(
                key: const Key('admin_add_user'),
                label: 'Add user',
                icon: Icons.person_add_alt_outlined,
                color: AppColors.primary,
                onTap: () => context.go('${Routes.admin}/users'),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: ActionTile(
                key: const Key('admin_csv_import'),
                label: 'CSV import',
                icon: Icons.upload_file_outlined,
                color: AppColors.teal,
                onTap: () => context.go('${Routes.admin}/users'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        DashboardSection(
          title: 'Faculties and departments',
          trailing: faculties.isEmpty ? null : '${faculties.length}',
          emptyKey: const Key('admin_faculties_empty'),
          emptyMessage: 'No faculties yet. Faculties and departments you add '
              'in University structure will appear here.',
          children: [
            for (final faculty in faculties)
              HomeCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      faculty.name,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      faculty.departments.isEmpty
                          ? 'No departments yet'
                          : faculty.departments.join(' • '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const RoleMoreSection(role: UserRole.universityAdmin),
      ],
    );
  }
}
