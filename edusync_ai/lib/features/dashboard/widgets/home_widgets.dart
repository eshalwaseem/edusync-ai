import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/navigation/role_navigation.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../shared/widgets/brand.dart';
import '../../auth/models/user_role.dart';
import '../../profile/cubit/profile_cubit.dart';
import '../../profile/models/user_profile.dart';
import 'theme_menu_button.dart';

// Building blocks of the home screens, after docs/edusync_ui_screens.pdf
// (pages 2, 5 and 11).

Color homeBackground(BuildContext context) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.light
      ? AppColors.pageBackground
      : theme.colorScheme.surface;
}

const codeStyle = TextStyle(
  fontFamily: 'Menlo',
  fontFamilyFallback: ['Courier New', 'monospace'],
  fontSize: 12.5,
  fontWeight: FontWeight.w600,
);

/// "1,840" for 1840.
String formatCount(int value) {
  final digits = value.abs().toString();
  final out = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

Responsibilities _held(BuildContext context) =>
    context.select<ProfileCubit, Responsibilities>(
      (cubit) => cubit.state.profile?.responsibilities ?? Responsibilities.none,
    );

/// The top card: logo, product name, "DSU • Student" and the theme button.
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, required this.portal});

  final String portal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = context.select<ProfileCubit, String>(
      (cubit) => cubit.state.profile?.university?.code ?? '',
    );
    return HomeCard(
      key: const Key('home_header'),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          const BrandLogo(size: 40),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'eduSync AI',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  code.isEmpty ? portal : '$code • $portal',
                  style: codeStyle.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const ThemeMenuButton(),
        ],
      ),
    );
  }
}

/// A white, outlined, rounded card. Tappable when [onTap] is given.
class HomeCard extends StatelessWidget {
  const HomeCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      side: BorderSide(color: scheme.outlineVariant),
    );
    return Material(
      color: scheme.surfaceContainerLowest,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// The lavender card at the top of a dashboard, with two soft circles.
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final circle = scheme.primary.withValues(alpha: 0.10);
    return Container(
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -40,
            top: -30,
            child: _Circle(size: 150, color: circle),
          ),
          Positioned(
            right: -10,
            bottom: -30,
            child: _Circle(size: 80, color: circle),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      );
}

/// A large coloured button with an icon above its label.
class ActionTile extends StatelessWidget {
  const ActionTile({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Colors.white),
              const SizedBox(height: AppSpacing.xl),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A total: label and icon on top, the number below.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.iconColor,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, style: theme.textTheme.labelLarge),
              ),
              Icon(icon, size: 20, color: iconColor),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            formatCount(value),
            style: theme.textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// A small rounded label, such as "48 students" or "Isolated".
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    required this.icon,
    this.color,
  });

  final String label;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = color ?? scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// The dark bottom bar with the role's tabs ([tabsFor]). [current] is the id
/// of the open tab: `home`, `profile` or a menu item id.
class RoleBottomBar extends StatelessWidget {
  const RoleBottomBar({super.key, required this.role, required this.current});

  final UserRole role;
  final String current;

  @override
  Widget build(BuildContext context) {
    final tabs = tabsFor(role, _held(context));
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Container(
          key: const Key('role_bottom_bar'),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: AppColors.navy,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              for (final tab in tabs)
                Expanded(
                  child: _TabButton(
                    tab: tab,
                    selected: tab.id == current,
                    onTap: tab.id == current
                        ? null
                        : () => context.go(tabLocation(role, tab)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.tab, required this.selected, this.onTap});

  final RoleTab tab;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : AppColors.onNavyMuted;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('tab_${tab.id}'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(tab.icon, color: color, size: 22),
                const SizedBox(height: 2),
                Text(
                  tab.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The role's menu items that are not in the bottom bar ([moreItemsFor]).
class RoleMoreSection extends StatelessWidget {
  const RoleMoreSection({super.key, required this.role});

  final UserRole role;

  @override
  Widget build(BuildContext context) {
    final items = moreItemsFor(role, _held(context));
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      key: const Key('home_more'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('More', style: sectionTitleStyle(context)),
        const SizedBox(height: AppSpacing.md),
        for (final item in items) ...[
          HomeCard(
            key: Key('nav_${item.id}'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            onTap: () => context.go(routeOf(role, item)),
            child: Row(
              children: [
                Icon(item.icon, color: theme.colorScheme.primary),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: Text(item.label)),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}

TextStyle? sectionTitleStyle(BuildContext context) => Theme.of(context)
    .textTheme
    .titleLarge
    ?.copyWith(fontWeight: FontWeight.w700);
