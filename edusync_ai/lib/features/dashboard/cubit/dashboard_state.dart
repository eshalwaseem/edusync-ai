part of 'dashboard_cubit.dart';

enum DashboardStatus { loading, empty, ready, failure }

final class DashboardState extends Equatable {
  const DashboardState({
    required this.role,
    this.status = DashboardStatus.loading,
    this.data,
    this.errorMessage,
  });

  final UserRole role;
  final DashboardStatus status;

  final DashboardData? data;
  final String? errorMessage;

  DashboardState copyWith({
    DashboardStatus? status,
    DashboardData? data,
    String? errorMessage,
  }) {
    return DashboardState(
      role: role,
      status: status ?? this.status,
      data: data ?? this.data,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [role, status, data, errorMessage];
}
