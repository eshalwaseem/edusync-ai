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

class TeacherDashboardView extends StatelessWidget {
  const TeacherDashboardView({super.key, required this.data});

  final TeacherDashboardData data;

  static String studentsLabel(int count) =>
      count == 1 ? '1 student' : '$count students';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fullName = context.select<ProfileCubit, String>(
      (cubit) => cubit.state.profile?.fullName.trim() ?? '',
    );
    final courses = data.assignedCourses;

    return ListView(
      key: const Key('teacher_dashboard'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        HeroCard(
          key: const Key('teacher_hero'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (data.universityName.isNotEmpty)
                Text(
                  data.universityName,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                fullName.isEmpty ? 'Welcome back' : fullName,
                style: theme.textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: ActionTile(
                key: const Key('teacher_upload_material'),
                label: 'Upload material',
                icon: Icons.upload_file_outlined,
                color: AppColors.primary,
                onTap: () => context.go('${Routes.teacher}/materials'),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: ActionTile(
                key: const Key('teacher_mark_attendance'),
                label: 'Mark attendance',
                icon: Icons.fact_check_outlined,
                color: AppColors.teal,
                onTap: () => context.go('${Routes.teacher}/attendance'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        DashboardSection(
          title: 'Assigned courses',
          trailing: courses.isEmpty ? null : '${courses.length} active',
          emptyKey: const Key('teacher_courses_empty'),
          emptyMessage:
              'No assigned courses yet. Courses you teach will appear here.',
          children: [
            for (final course in courses)
              CourseCard(
                key: Key('teacher_course_${course.id}'),
                course: course,
                badge: Pill(
                  icon: Icons.people_outline,
                  label: studentsLabel(course.enrolledStudents ?? 0),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        DashboardSection(
          title: 'Recently uploaded',
          emptyKey: const Key('teacher_uploads_empty'),
          emptyMessage:
              'No uploads yet. Materials you upload will appear here.',
          children: [
            for (final material in data.recentMaterials)
              MaterialCard(material: material),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const RoleMoreSection(role: UserRole.teacher),
      ],
    );
  }
}
