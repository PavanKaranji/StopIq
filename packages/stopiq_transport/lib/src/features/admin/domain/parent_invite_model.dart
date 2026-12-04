import 'package:flutter/foundation.dart';

@immutable
class ParentInvite {
  final String inviteId;
  final String schoolId;
  final String studentId;
  final String? phone;
  final String? email;
  final String status; // 'pending' | 'accepted'
  final DateTime createdAt;

  const ParentInvite({
    required this.inviteId,
    required this.schoolId,
    required this.studentId,
    this.phone,
    this.email,
    this.status = 'pending',
    required this.createdAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'inviteId': inviteId,
      'schoolId': schoolId,
      'studentId': studentId,
      'phone': phone,
      'email': email,
      'status': status,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory ParentInvite.fromJson(Map<String, dynamic> json) {
    return ParentInvite(
      inviteId: json['inviteId'] as String? ?? '',
      schoolId: json['schoolId'] as String? ?? '',
      studentId: json['studentId'] as String? ?? '',
      phone: json['phone'] as String?,
      email: json['email'] as String?,
      status: json['status'] as String? ?? 'pending',
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
    );
  }

  ParentInvite copyWith({
    String? inviteId,
    String? schoolId,
    String? studentId,
    String? phone,
    String? email,
    String? status,
    DateTime? createdAt,
  }) {
    return ParentInvite(
      inviteId: inviteId ?? this.inviteId,
      schoolId: schoolId ?? this.schoolId,
      studentId: studentId ?? this.studentId,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ParentInvite &&
        other.inviteId == inviteId &&
        other.schoolId == schoolId &&
        other.studentId == studentId &&
        other.phone == phone &&
        other.email == email &&
        other.status == status &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode {
    return Object.hash(
      inviteId,
      schoolId,
      studentId,
      phone,
      email,
      status,
      createdAt,
    );
  }

  @override
  String toString() {
    return 'ParentInvite(inviteId: $inviteId, schoolId: $schoolId, '
        'studentId: $studentId, phone: $phone, email: $email, '
        'status: $status, createdAt: $createdAt)';
  }
}
