import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../models/dashboard_data.dart';
import 'home_widgets.dart';

/// A titled list of cards. With no items it shows [emptyMessage] instead
/// (NFR-026), so each list has its own empty state.
class DashboardSection extends StatelessWidget {
  const DashboardSection({
    super.key,
    required this.title,
    required this.emptyKey,
    required this.emptyMessage,
    required this.children,
    this.trailing,
  });

  final String title;
  final Key emptyKey;
  final String emptyMessage;
  final List<Widget> children;

  /// Shown at the right of the title, such as "4 active".
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: sectionTitleStyle(context))),
            if (trailing != null)
              Text(
                trailing!,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (children.isEmpty)
          HomeCard(
            key: emptyKey,
            child: Text(emptyMessage, style: theme.textTheme.bodyMedium),
          )
        else
          for (final child in children) ...[
            child,
            const SizedBox(height: AppSpacing.md),
          ],
      ],
    );
  }
}

/// A course: code on top, title below; at the right a [badge] or, when it can
/// be opened, a chevron.
class CourseCard extends StatelessWidget {
  const CourseCard({super.key, required this.course, this.badge, this.onTap});

  final CourseSummary course;
  final Widget? badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return HomeCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  course.code,
                  style: codeStyle.copyWith(color: theme.colorScheme.primary),
                ),
              ),
              if (badge != null)
                badge!
              else if (onTap != null)
                const Icon(Icons.chevron_right, size: 20),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            course.title,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// A material: course code on top, title, then the upload date.
class MaterialCard extends StatelessWidget {
  const MaterialCard({super.key, required this.material});

  final MaterialSummary material;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = materialDate(context, material);
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            material.courseCode,
            style: codeStyle.copyWith(color: theme.colorScheme.primary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            material.title,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (date != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              date,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

/// "1 Jan 2027" for a material, or null when the date is unknown.
String? materialDate(BuildContext context, MaterialSummary material) {
  final date = material.uploadedAt;
  if (date == null) return null;
  return MaterialLocalizations.of(context).formatMediumDate(date.toLocal());
}
