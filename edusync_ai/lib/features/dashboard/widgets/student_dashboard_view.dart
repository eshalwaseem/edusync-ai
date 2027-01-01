import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../models/dashboard_data.dart';

class StudentDashboardView extends StatelessWidget {
  const StudentDashboardView({super.key, required this.data});

  final StudentDashboardData data;

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const Key('student_dashboard'),
      padding: const EdgeInsets.all(AppSpacing.lg),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        if (data.aiAssistantAvailable) ...[
          const _AssistantShortcut(),
          const SizedBox(height: AppSpacing.xl),
        ],
        _Section(
          title: 'My courses',
          emptyKey: const Key('student_courses_empty'),
          emptyMessage: 'No courses yet. Your enrolled courses will appear here.',
          children: [
            for (final course in data.enrolledCourses)
              ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: Text(course.title),
                subtitle: Text(course.code),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        _Section(
          title: 'Recent materials',
          emptyKey: const Key('student_materials_empty'),
          emptyMessage:
              'No materials yet. New materials from your courses will appear here.',
          children: [
            for (final material in data.recentMaterials)
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(material.title),
                subtitle: Text(_subtitle(context, material)),
              ),
          ],
        ),
      ],
    );
  }

  static String _subtitle(BuildContext context, MaterialSummary material) {
    final date = material.uploadedAt;
    if (date == null) return material.courseCode;
    final day = MaterialLocalizations.of(context).formatMediumDate(date.toLocal());
    return '${material.courseCode} · $day';
  }
}

class _AssistantShortcut extends StatelessWidget {
  const _AssistantShortcut();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const Key('student_assistant_shortcut'),
      color: theme.colorScheme.primaryContainer,
      child: ListTile(
        contentPadding: const EdgeInsets.all(AppSpacing.lg),
        leading: Icon(
          Icons.smart_toy_outlined,
          color: theme.colorScheme.onPrimaryContainer,
        ),
        title: Text(
          'AI Course Assistant',
          style: TextStyle(color: theme.colorScheme.onPrimaryContainer),
        ),
        subtitle: Text(
          'Ask questions about your course materials.',
          style: TextStyle(color: theme.colorScheme.onPrimaryContainer),
        ),
        trailing: Icon(
          Icons.chevron_right,
          color: theme.colorScheme.onPrimaryContainer,
        ),
        onTap: () => context.go('${Routes.student}/assistant'),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.emptyKey,
    required this.emptyMessage,
    required this.children,
  });

  final String title;
  final Key emptyKey;
  final String emptyMessage;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        Card(
          child: children.isEmpty
              ? Padding(
                  key: emptyKey,
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Text(emptyMessage, style: theme.textTheme.bodyMedium),
                )
              : Column(children: children),
        ),
      ],
    );
  }
}
