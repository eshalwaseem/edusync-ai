import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../auth/models/user_role.dart';
import '../cubit/dashboard_cubit.dart';
import '../data/dashboard_repository.dart';
import '../models/dashboard_data.dart';
import '../widgets/widgets.dart';

class AdminHomePage extends StatelessWidget {
  const AdminHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) {
        final cubit = DashboardCubit(
          role: UserRole.universityAdmin,
          loader: context.read<DashboardRepository>().load,
        );
        unawaited(cubit.load());
        return cubit;
      },
      child: RoleHomeView(
        role: UserRole.universityAdmin,
        portal: 'Admin',
        icon: Icons.account_balance_outlined,
        emptyTitle: 'Nothing to show yet',
        emptyMessage: 'Totals of students, teachers and courses, and an '
            'overview of faculties and departments, will appear here.',
        readyBuilder: (context, data) => data is AdminDashboardData
            ? AdminDashboardView(data: data)
            : ListView(),
      ),
    );
  }
}
