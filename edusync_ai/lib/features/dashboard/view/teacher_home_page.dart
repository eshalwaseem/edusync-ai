import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../auth/models/user_role.dart';
import '../cubit/dashboard_cubit.dart';
import '../widgets/widgets.dart';

class TeacherHomePage extends StatelessWidget {
  const TeacherHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) {
        final cubit = DashboardCubit(role: UserRole.teacher);
        unawaited(cubit.load());
        return cubit;
      },
      child: const RoleHomeView(
        role: UserRole.teacher,
        portal: 'Faculty Portal',
        icon: Icons.co_present_outlined,
        emptyTitle: 'No assigned courses yet',
        emptyMessage: 'Your assigned courses, enrolled students and recent uploads will appear here.',
      ),
    );
  }
}
