import 'package:bloc_test/bloc_test.dart';
import 'package:edusync_ai/features/auth/models/user_role.dart';
import 'package:edusync_ai/features/dashboard/cubit/dashboard_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DashboardCubit', () {
    blocTest<DashboardCubit, DashboardState>(
      'with no summary endpoint yet the dashboard is empty',
      build: () => DashboardCubit(role: UserRole.student),
      act: (cubit) => cubit.load(),
      expect: () => const [
        DashboardState(role: UserRole.student, status: DashboardStatus.loading),
        DashboardState(role: UserRole.student, status: DashboardStatus.empty),
      ],
    );

    const items = [DashboardSummaryItem(label: 'My courses', value: '5')];

    blocTest<DashboardCubit, DashboardState>(
      'summary items make the dashboard ready',
      build: () => DashboardCubit(
        role: UserRole.teacher,
        loader: (_) async => items,
      ),
      act: (cubit) => cubit.load(),
      expect: () => const [
        DashboardState(role: UserRole.teacher, status: DashboardStatus.loading),
        DashboardState(
          role: UserRole.teacher,
          status: DashboardStatus.ready,
          items: items,
        ),
      ],
    );

    blocTest<DashboardCubit, DashboardState>(
      'a failed load shows an error state',
      build: () => DashboardCubit(
        role: UserRole.universityAdmin,
        loader: (_) async => throw Exception('offline'),
      ),
      act: (cubit) => cubit.load(),
      expect: () => const [
        DashboardState(
          role: UserRole.universityAdmin,
          status: DashboardStatus.loading,
        ),
        DashboardState(
          role: UserRole.universityAdmin,
          status: DashboardStatus.failure,
          errorMessage: 'Something went wrong. Please try again.',
        ),
      ],
    );
  });
}
