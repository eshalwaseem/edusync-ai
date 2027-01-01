import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/navigation/role_navigation.dart';
import '../../../core/router/not_found_page.dart';
import '../../../shared/widgets/widgets.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../auth/models/user_role.dart';
import '../../profile/cubit/profile_cubit.dart';
import '../../profile/models/user_profile.dart';
import '../widgets/home_widgets.dart';


class FeaturePage extends StatelessWidget {
  const FeaturePage({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final role = context.select<AuthBloc, UserRole?>((bloc) => bloc.state.role);
    final held = context.select<ProfileCubit, Responsibilities>(
      (cubit) => cubit.state.profile?.responsibilities ?? Responsibilities.none,
    );
    final item = role == null ? null : navItemFor(role, held, id);
    if (role == null || item == null) return const NotFoundPage();

    return Scaffold(
      appBar: AppBar(title: Text(item.label)),
      bottomNavigationBar: RoleBottomBar(role: role, current: item.id),
      body: EmptyStateView(
        icon: item.icon,
        title: 'Coming in ${item.comingIn}',
        message: '${item.label} is planned and will appear here.',
      ),
    );
  }
}
