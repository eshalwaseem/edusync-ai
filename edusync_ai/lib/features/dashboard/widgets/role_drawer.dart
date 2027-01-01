import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/navigation/role_navigation.dart';
import '../../../core/router/routes.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../auth/models/user_role.dart';
import '../../profile/cubit/profile_cubit.dart';
import '../../profile/models/user_profile.dart';

class RoleDrawer extends StatelessWidget {
  const RoleDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final role = context.select<AuthBloc, UserRole?>((bloc) => bloc.state.role);
    final profile =
        context.select<ProfileCubit, UserProfile?>((cubit) => cubit.state.profile);
    if (role == null) return const Drawer();
    final held = profile?.responsibilities ?? Responsibilities.none;
    final items = navigationFor(role, held);

    void open(String location) {
      Navigator.of(context).pop(); // close the drawer
      context.go(location);
    }

    return NavigationDrawer(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 16, 16, 10),
          child: Text(
            profile?.fullName ?? '',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        ListTile(
          key: const Key('nav_home'),
          leading: const Icon(Icons.home_outlined),
          title: const Text('Home'),
          onTap: () => open(Routes.homeFor(role)),
        ),
        for (final item in items)
          ListTile(
            key: Key('nav_${item.id}'),
            leading: Icon(item.icon),
            title: Text(item.label),
            onTap: () => open(routeOf(role, item)),
          ),
        const Divider(),
        ListTile(
          key: const Key('nav_profile'),
          leading: const Icon(Icons.person_outline),
          title: const Text('My profile'),
          onTap: () {
            Navigator.of(context).pop();
            context.push(Routes.profile);
          },
        ),
      ],
    );
  }
}
