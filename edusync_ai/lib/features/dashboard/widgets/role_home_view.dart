import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../shared/widgets/widgets.dart';
import '../../../core/router/routes.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../profile/cubit/profile_cubit.dart';
import '../cubit/dashboard_cubit.dart';
import 'role_drawer.dart';
import 'theme_menu_button.dart';

class RoleHomeView extends StatelessWidget {
  const RoleHomeView({
    super.key,
    required this.title,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.icon,
  });

  final String title;
  final String emptyTitle;
  final String emptyMessage;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final firstName = context.select<ProfileCubit, String>(
      (cubit) => cubit.state.profile?.firstName ?? '',
    );

    return Scaffold(
      drawer: const RoleDrawer(),
      appBar: AppBar(
        title: Text(firstName.isEmpty ? title : 'Hi, $firstName'),
        actions: [
          IconButton(
            key: const Key('home_profile'),
            tooltip: 'My profile',
            icon: const Icon(Icons.person_outline),
            onPressed: () => context.push(Routes.profile),
          ),
          const ThemeMenuButton(),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () =>
                context.read<AuthBloc>().add(const AuthSignOutRequested()),
          ),
        ],
      ),
      body: BlocBuilder<DashboardCubit, DashboardState>(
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
                child: ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  itemCount: state.items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.md),
                  itemBuilder: (context, index) {
                    final item = state.items[index];
                    return Card(
                      child: ListTile(
                        title: Text(item.label),
                        trailing: Text(
                          item.value,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    );
                  },
                ),
              ),
          };
        },
      ),
    );
  }
}
