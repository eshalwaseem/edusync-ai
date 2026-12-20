import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../shared/widgets/state_views.dart';
import '../../auth/models/user_role.dart';

part 'dashboard_state.dart';


class DashboardCubit extends Cubit<DashboardState> {
  DashboardCubit({required UserRole role, DashboardLoader? loader})
      : _loader = loader ?? _noSummaryYet,
        super(DashboardState(role: role));

  final DashboardLoader _loader;

  Future<void> load() async {
    emit(state.copyWith(status: DashboardStatus.loading));
    await _fetch();
  }

  /// Pull-to-refresh: keeps the current items on screen while loading.
  Future<void> refresh() => _fetch();

  Future<void> _fetch() async {
    try {
      final items = await _loader(state.role);
      emit(
        state.copyWith(
          status: items.isEmpty ? DashboardStatus.empty : DashboardStatus.ready,
          items: items,
        ),
      );
    } on Object catch (error) {
      emit(
        state.copyWith(
          status: DashboardStatus.failure,
          errorMessage: errorMessageOf(error),
        ),
      );
    }
  }


  static Future<List<DashboardSummaryItem>> _noSummaryYet(UserRole role) async =>
      const [];
}

/// Fetches the summary cards for [role].
typedef DashboardLoader = Future<List<DashboardSummaryItem>> Function(
  UserRole role,
);
