import 'package:bloc_test/bloc_test.dart';
import 'package:edusync_ai/features/auth/models/user_role.dart';
import 'package:edusync_ai/features/dashboard/cubit/dashboard_cubit.dart';
import 'package:edusync_ai/features/dashboard/models/dashboard_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const data = StudentDashboardData(
    universityName: 'DHA Suffa University',
    aiAssistantAvailable: true,
  );

  group('DashboardCubit (NFR-026)', () {
    blocTest<DashboardCubit, DashboardState>(
      'a role whose dashboard is not built yet shows the empty state',
      build: () => DashboardCubit(role: UserRole.teacher),
      act: (cubit) => cubit.load(),
      expect: () => const [
        DashboardState(role: UserRole.teacher, status: DashboardStatus.loading),
        DashboardState(role: UserRole.teacher, status: DashboardStatus.empty),
      ],
    );

    blocTest<DashboardCubit, DashboardState>(
      'loaded data makes the dashboard ready',
      build: () => DashboardCubit(
        role: UserRole.student,
        loader: () async => data,
      ),
      act: (cubit) => cubit.load(),
      expect: () => const [
        DashboardState(role: UserRole.student, status: DashboardStatus.loading),
        DashboardState(
          role: UserRole.student,
          status: DashboardStatus.ready,
          data: data,
        ),
      ],
    );

    blocTest<DashboardCubit, DashboardState>(
      'a failed load shows an error state',
      build: () => DashboardCubit(
        role: UserRole.student,
        loader: () async => throw Exception('offline'),
      ),
      act: (cubit) => cubit.load(),
      expect: () => const [
        DashboardState(role: UserRole.student, status: DashboardStatus.loading),
        DashboardState(
          role: UserRole.student,
          status: DashboardStatus.failure,
          errorMessage: 'Something went wrong. Please try again.',
        ),
      ],
    );

    blocTest<DashboardCubit, DashboardState>(
      'retry after an error loads again',
      build: () {
        var calls = 0;
        return DashboardCubit(
          role: UserRole.student,
          loader: () async {
            if (calls++ == 0) throw Exception('offline');
            return data;
          },
        );
      },
      act: (cubit) async {
        await cubit.load();
        await cubit.load();
      },
      skip: 2,
      expect: () => const [
        DashboardState(role: UserRole.student, status: DashboardStatus.loading),
        DashboardState(
          role: UserRole.student,
          status: DashboardStatus.ready,
          data: data,
        ),
      ],
    );

    blocTest<DashboardCubit, DashboardState>(
      'pull-to-refresh keeps the data on screen while loading',
      build: () => DashboardCubit(
        role: UserRole.student,
        loader: () async => data,
      ),
      seed: () => const DashboardState(
        role: UserRole.student,
        status: DashboardStatus.ready,
        data: data,
      ),
      act: (cubit) => cubit.refresh(),
      expect: () => const <DashboardState>[], // same state: nothing flickers
    );
  });
}
