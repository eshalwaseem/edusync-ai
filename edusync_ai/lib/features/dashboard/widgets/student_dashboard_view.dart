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

/// DASH-02 (FR-051), laid out as page 2 of docs/edusync_ui_screens.pdf.
class StudentDashboardView extends StatelessWidget {
  const StudentDashboardView({super.key, required this.data});

  final StudentDashboardData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final firstName = context.select<ProfileCubit, String>(
      (cubit) => cubit.state.profile?.firstName ?? '',
    );
    final courses = data.enrolledCourses;

    return ListView(
      key: const Key('student_dashboard'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        if (data.universityName.isNotEmpty)
          Text(
            data.universityName,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        Text(
          firstName.isEmpty ? 'Welcome back' : 'Welcome back, $firstName',
          key: const Key('student_welcome'),
          style: theme.textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (data.aiAssistantAvailable) ...[
          const _AssistantCard(),
          const SizedBox(height: AppSpacing.xl),
        ],
        DashboardSection(
          title: 'Enrolled courses',
          trailing: courses.isEmpty ? null : '${courses.length} active',
          emptyKey: const Key('student_courses_empty'),
          emptyMessage: 'No courses yet. Your enrolled courses will appear here.',
          children: [
            for (final course in courses)
              CourseCard(
                key: Key('student_course_${course.id}'),
                course: course,
                onTap: () => context.go('${Routes.student}/courses'),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        DashboardSection(
          title: 'Recent materials',
          emptyKey: const Key('student_materials_empty'),
          emptyMessage:
              'No materials yet. New materials from your courses will appear here.',
          children: [
            for (final material in data.recentMaterials)
              MaterialCard(material: material),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const RoleMoreSection(role: UserRole.student),
      ],
    );
  }
}

class _AssistantCard extends StatelessWidget {
  const _AssistantCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return HeroCard(
      key: const Key('student_assistant_shortcut'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI Course Assistant',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Ask grounded questions from your course materials',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.teal.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: const Icon(Icons.auto_awesome, color: AppColors.teal),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            key: const Key('student_ask_assistant'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.teal,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.chat_bubble_outline),
            label: const Text('Ask AI Assistant'),
            onPressed: () => context.go('${Routes.student}/assistant'),
          ),
        ],
      ),
    );
  }
}
