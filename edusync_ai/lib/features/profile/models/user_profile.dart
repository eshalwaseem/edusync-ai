import 'package:equatable/equatable.dart';

import 'responsibilities.dart';

export 'responsibilities.dart';

class UniversityRef extends Equatable {
  const UniversityRef({required this.id, required this.code, required this.name});

  factory UniversityRef.fromJson(Map<String, dynamic> json) => UniversityRef(
        id: json['id'] as String? ?? '',
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '',
      );

  final String id;
  final String code;
  final String name;

  @override
  List<Object?> get props => [id, code, name];
}

class UserProfile extends Equatable {
  const UserProfile({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
    required this.status,
    required this.mustChangePassword,
    this.phone,
    this.university,
    this.responsibilities = Responsibilities.none,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final role = json['role'];
    if (role is! String) {
      throw const FormatException('Profile has no role.');
    }
    final university = json['university'];
    return UserProfile(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      role: role,
      status: json['status'] as String? ?? '',
      mustChangePassword: json['must_change_password'] == true,
      phone: json['phone'] as String?,
      university: university is Map<String, dynamic>
          ? UniversityRef.fromJson(university)
          : null,
      responsibilities: Responsibilities.fromJson(json['responsibilities']),
    );
  }

  final String id;
  final String email;
  final String fullName;

  final String role;
  final String status;
  final bool mustChangePassword;
  final String? phone;
  final UniversityRef? university;
  final Responsibilities responsibilities;

  String get firstName {
    final name = fullName.trim();
    return name.isEmpty ? '' : name.split(RegExp(r'\s+')).first;
  }

  @override
  List<Object?> get props =>
      [
        id,
        email,
        fullName,
        role,
        status,
        mustChangePassword,
        phone,
        university,
        responsibilities,
      ];
}
