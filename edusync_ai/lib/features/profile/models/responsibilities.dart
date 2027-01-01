import 'package:equatable/equatable.dart';

class Responsibilities extends Equatable {
  const Responsibilities({
    this.departmentHeadOf = const [],
    this.eventsSupervisor = false,
    this.societies = const [],
    this.eventStaffFor = const [],
  });

  factory Responsibilities.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return none;
    List<Map<String, dynamic>> list(String key) => [
          for (final item in json[key] as List? ?? const [])
            if (item is Map<String, dynamic>) item,
        ];
    return Responsibilities(
      departmentHeadOf: [
        for (final d in list('department_head_of')) d['name'] as String? ?? '',
      ],
      eventsSupervisor: json['events_supervisor'] == true,
      societies: [
        for (final s in list('societies'))
          SocietyRole(s['name'] as String? ?? '', s['role'] as String? ?? ''),
      ],
      eventStaffFor: [
        for (final e in list('event_staff_for')) e['title'] as String? ?? '',
      ],
    );
  }

  static const none = Responsibilities();

  /// Names of the departments the user heads.
  final List<String> departmentHeadOf;
  final bool eventsSupervisor;
  final List<SocietyRole> societies;

  final List<String> eventStaffFor;

  bool get isDepartmentHead => departmentHeadOf.isNotEmpty;

  bool get leadsASociety => societies.any((s) => s.leads);

  bool get isEventStaff => eventStaffFor.isNotEmpty;

  @override
  List<Object?> get props =>
      [departmentHeadOf, eventsSupervisor, societies, eventStaffFor];
}

class SocietyRole extends Equatable {
  const SocietyRole(this.society, this.role);

  final String society;

  final String role;

  bool get leads => role == 'president' || role == 'organizer';

  @override
  List<Object?> get props => [society, role];
}
