import 'package:flutter/foundation.dart';

enum UserRole {
  transportAdmin,
  driver,
  parent,
} // Display enum only; claims use transport_admin.

/// User profile configuration mapping.
///
/// Written manually to avoid build_runner compilation issues.
@immutable
class UserProfile {
  final String uid;
  final String? email;
  final String? phoneNumber;
  final String name;
  final String role; // 'transport_admin' | 'driver' | 'parent'
  final String schoolId;
  final String tenantId;
  final String branchId;

  String get scopePath {
    if (tenantId.isEmpty || branchId.isEmpty) {
      throw StateError('Missing transport scope');
    }
    return 'tenants/$tenantId/branches/$branchId';
  }

  final DateTime createdAt;
  final DateTime updatedAt;

  const UserProfile({
    required this.uid,
    this.email,
    this.phoneNumber,
    required this.name,
    required this.role,
    required this.schoolId,
    this.tenantId = '',
    this.branchId = '',
    required this.createdAt,
    required this.updatedAt,
  });

  UserProfile copyWith({
    String? uid,
    String? email,
    String? phoneNumber,
    String? name,
    String? role,
    String? schoolId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserProfile(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      name: name ?? this.name,
      role: role ?? this.role,
      schoolId: schoolId ?? this.schoolId,
      tenantId: tenantId,
      branchId: branchId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'uid': uid,
      'email': email,
      'phoneNumber': phoneNumber,
      'name': name,
      'role': role,
      'schoolId': schoolId,
      'tenantId': tenantId,
      'branchId': branchId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      uid: json['uid'] as String? ?? '',
      email: json['email'] as String?,
      phoneNumber: json['phoneNumber'] as String?,
      name: json['name'] as String? ?? 'Unknown',
      role: json['role'] as String? ?? 'parent',
      schoolId: json['schoolId'] as String? ?? '',
      tenantId: json['tenantId'] as String? ?? '',
      branchId: json['branchId'] as String? ?? '',
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is UserProfile &&
        other.uid == uid &&
        other.email == email &&
        other.phoneNumber == phoneNumber &&
        other.name == name &&
        other.role == role &&
        other.schoolId == schoolId &&
        other.tenantId == tenantId &&
        other.branchId == branchId &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode {
    return Object.hash(
      uid,
      email,
      phoneNumber,
      name,
      role,
      schoolId,
      createdAt,
      updatedAt,
    );
  }

  @override
  String toString() {
    return 'UserProfile(uid: $uid, email: $email, phoneNumber: $phoneNumber, name: $name, role: $role, schoolId: $schoolId)';
  }
}
