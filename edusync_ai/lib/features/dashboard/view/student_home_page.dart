import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../auth/models/user_role.dart';
import '../cubit/dashboard_cubit.dart';
import '../widgets/widgets.dart';

class StudentHomePage extends StatelessWidget {
  const StudentHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) {
        final cubit = DashboardCubit(role: UserRole.student);
        unawaited(cubit.load());
        return cubit;
      },
      child: const RoleHomeView(
        title: 'Student home',
        icon: Icons.school_outlined,
        emptyTitle: 'No courses yet',
        emptyMessage: 'Your enrolled courses and recent materials will appear here.',
      ),
    );
  }
}
