import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../shared/widgets/state_views.dart';
import '../../auth/models/user_role.dart';
import '../models/dashboard_data.dart';

part 'dashboard_state.dart';

typedef DashboardLoader = Future<DashboardData> Function();

class DashboardCubit extends Cubit<DashboardState> {
    DashboardCubit({required UserRole role, this._loader})
      : super(DashboardState(role: role));

  final DashboardLoader? _loader;

  Future<void> load() async {
    emit(state.copyWith(status: DashboardStatus.loading));
    await _fetch();
  }

  Future<void> refresh() => _fetch();

  Future<void> _fetch() async {
    final loader = _loader;
    if (loader == null) {
      emit(state.copyWith(status: DashboardStatus.empty));
      return;
    }
    try {
      final data = await loader();
      emit(state.copyWith(status: DashboardStatus.ready, data: data));
    } on Object catch (error) {
      emit(
        state.copyWith(
          status: DashboardStatus.failure,
          errorMessage: errorMessageOf(error),
        ),
      );
    }
  }
}
