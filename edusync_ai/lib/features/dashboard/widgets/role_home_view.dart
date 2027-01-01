import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/navigation/role_navigation.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../shared/widgets/widgets.dart';
import '../../auth/models/user_role.dart';
import '../cubit/dashboard_cubit.dart';
import '../models/dashboard_data.dart';
import 'home_widgets.dart';

/// The home screen of a role: header card, the dashboard, and the bottom bar
/// (docs/edusync_ui_screens.pdf).
class RoleHomeView extends StatelessWidget {
  const RoleHomeView({
    super.key,
    required this.role,
    required this.portal,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.icon,
    this.readyBuilder,
  });

  final UserRole role;

  /// Shown after the university code in the header, such as "Student".
  final String portal;
  final String emptyTitle;
  final String emptyMessage;
  final IconData icon;

  /// Draws the loaded dashboard. Must return a scrollable, so pull-to-refresh
  /// works.
  final Widget Function(BuildContext context, DashboardData data)? readyBuilder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: homeBackground(context),
      bottomNavigationBar: RoleBottomBar(role: role, current: homeTabId),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              child: HomeHeader(portal: portal),
            ),
            Expanded(child: _content()),
          ],
        ),
      ),
    );
  }

  Widget _content() {
    return BlocBuilder<DashboardCubit, DashboardState>(
      builder: (context, state) {
        final cubit = context.read<DashboardCubit>();
        return switch (state.status) {
          DashboardStatus.loading => const LoadingStateView(),
          DashboardStatus.failure => ErrorStateView(
              message: state.errorMessage ?? 'Something went wrong.',
              onRetry: cubit.load,
            ),
          DashboardStatus.empty => RefreshIndicator(
              onRefresh: cubit.refresh,
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: SizedBox(
                    height: constraints.maxHeight,
                    child: EmptyStateView(
                      title: emptyTitle,
                      message: emptyMessage,
                      icon: icon,
                    ),
                  ),
                ),
              ),
            ),
          DashboardStatus.ready => RefreshIndicator(
              onRefresh: cubit.refresh,
              child: state.data != null && readyBuilder != null
                  ? readyBuilder!(context, state.data!)
                  : ListView(
                      children: [
                        EmptyStateView(
                          title: emptyTitle,
                          message: emptyMessage,
                          icon: icon,
                        ),
                      ],
                    ),
            ),
        };
      },
    );
  }
}
