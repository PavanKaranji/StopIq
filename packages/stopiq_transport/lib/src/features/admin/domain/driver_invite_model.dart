import 'package:flutter/foundation.dart';

@immutable
class DriverInvite {
  final String inviteId;
  final String schoolId;
  final String? phone;
  final String? email;
  final String status; // 'pending' | 'accepted'
  final String createdBy; // admin uid
  final DateTime createdAt;

  const DriverInvite({
    required this.inviteId,
    required this.schoolId,
    this.phone,
    this.email,
    this.status = 'pending',
    required this.createdBy,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'inviteId': inviteId,
      'schoolId': schoolId,
      'phone': phone,
      'email': email,
      'status': status,
      'createdBy': createdBy,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory DriverInvite.fromJson(Map<String, dynamic> json) {
    return DriverInvite(
      inviteId: json['inviteId'] as String? ?? '',
      schoolId: json['schoolId'] as String? ?? '',
      phone: json['phone'] as String?,
      email: json['email'] as String?,
      status: json['status'] as String? ?? 'pending',
      createdBy: json['createdBy'] as String? ?? '',
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
    );
  }

  DriverInvite copyWith({
    String? inviteId,
    String? schoolId,
    String? phone,
    String? email,
    String? status,
    String? createdBy,
    DateTime? createdAt,
  }) {
    return DriverInvite(
      inviteId: inviteId ?? this.inviteId,
      schoolId: schoolId ?? this.schoolId,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      status: status ?? this.status,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DriverInvite &&
        other.inviteId == inviteId &&
        other.schoolId == schoolId &&
        other.phone == phone &&
        other.email == email &&
        other.status == status &&
        other.createdBy == createdBy &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode {
    return Object.hash(
      inviteId,
      schoolId,
      phone,
      email,
      status,
      createdBy,
      createdAt,
    );
  }

  @override
  String toString() {
    return 'DriverInvite(inviteId: $inviteId, schoolId: $schoolId, '
        'phone: $phone, email: $email, status: $status, '
        'createdBy: $createdBy, createdAt: $createdAt)';
  }
}
