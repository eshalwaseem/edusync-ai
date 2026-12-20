part of 'dashboard_cubit.dart';

enum DashboardStatus { loading, empty, ready, failure }

final class DashboardSummaryItem extends Equatable {
  const DashboardSummaryItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  List<Object?> get props => [label, value];
}

final class DashboardState extends Equatable {
  const DashboardState({
    required this.role,
    this.status = DashboardStatus.loading,
    this.items = const [],
    this.errorMessage,
  });

  final UserRole role;
  final DashboardStatus status;
  final List<DashboardSummaryItem> items;
  final String? errorMessage;

  DashboardState copyWith({
    DashboardStatus? status,
    List<DashboardSummaryItem>? items,
    String? errorMessage,
  }) {
    return DashboardState(
      role: role,
      status: status ?? this.status,
      items: items ?? this.items,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [role, status, items, errorMessage];
}
