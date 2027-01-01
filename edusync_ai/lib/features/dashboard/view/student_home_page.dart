import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../auth/models/user_role.dart';
import '../cubit/dashboard_cubit.dart';
import '../data/dashboard_repository.dart';
import '../models/dashboard_data.dart';
import '../widgets/widgets.dart';

class StudentHomePage extends StatelessWidget {
  const StudentHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) {
        final cubit = DashboardCubit(
          role: UserRole.student,
          loader: context.read<DashboardRepository>().load,
        );
        unawaited(cubit.load());
        return cubit;
      },
      child: RoleHomeView(
        role: UserRole.student,
        portal: 'Student',
        icon: Icons.school_outlined,
        emptyTitle: 'No courses yet',
        emptyMessage: 'Your enrolled courses and recent materials will appear here.',
        readyBuilder: (context, data) => data is StudentDashboardData
            ? StudentDashboardView(data: data)
            : ListView(),
      ),
    );
  }
}
