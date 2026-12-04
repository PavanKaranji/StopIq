import 'package:flutter/foundation.dart';

@immutable
class TripAttendanceRecord {
  final String studentId;
  final String studentName;
  final String stopId;
  final String status; // 'not_boarded' | 'boarded' | 'absent' | 'deboarded'
  final DateTime? boardedAt;
  final DateTime? deboardedAt;
  final String markedBy; // driverId
  final String markedVia; // 'individual' | 'bulk'

  const TripAttendanceRecord({
    required this.studentId,
    required this.studentName,
    required this.stopId,
    this.status = 'not_boarded',
    this.boardedAt,
    this.deboardedAt,
    required this.markedBy,
    this.markedVia = 'individual',
  });

  Map<String, dynamic> toJson() {
    return {
      'studentId': studentId,
      'studentName': studentName,
      'stopId': stopId,
      'status': status,
      'boardedAt': boardedAt?.toIso8601String(),
      'deboardedAt': deboardedAt?.toIso8601String(),
      'markedBy': markedBy,
      'markedVia': markedVia,
    };
  }

  factory TripAttendanceRecord.fromJson(Map<String, dynamic> json) {
    return TripAttendanceRecord(
      studentId: json['studentId'] as String? ?? '',
      studentName: json['studentName'] as String? ?? '',
      stopId: json['stopId'] as String? ?? '',
      status: json['status'] as String? ?? 'not_boarded',
      boardedAt: json['boardedAt'] != null
          ? DateTime.parse(json['boardedAt'] as String)
          : null,
      deboardedAt: json['deboardedAt'] != null
          ? DateTime.parse(json['deboardedAt'] as String)
          : null,
      markedBy: json['markedBy'] as String? ?? '',
      markedVia: json['markedVia'] as String? ?? 'individual',
    );
  }

  TripAttendanceRecord copyWith({
    String? studentId,
    String? studentName,
    String? stopId,
    String? status,
    DateTime? boardedAt,
    DateTime? deboardedAt,
    String? markedBy,
    String? markedVia,
  }) {
    return TripAttendanceRecord(
      studentId: studentId ?? this.studentId,
      studentName: studentName ?? this.studentName,
      stopId: stopId ?? this.stopId,
      status: status ?? this.status,
      boardedAt: boardedAt ?? this.boardedAt,
      deboardedAt: deboardedAt ?? this.deboardedAt,
      markedBy: markedBy ?? this.markedBy,
      markedVia: markedVia ?? this.markedVia,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TripAttendanceRecord &&
        other.studentId == studentId &&
        other.studentName == studentName &&
        other.stopId == stopId &&
        other.status == status &&
        other.boardedAt == boardedAt &&
        other.deboardedAt == deboardedAt &&
        other.markedBy == markedBy &&
        other.markedVia == markedVia;
  }

  @override
  int get hashCode {
    return Object.hash(
      studentId,
      studentName,
      stopId,
      status,
      boardedAt,
      deboardedAt,
      markedBy,
      markedVia,
    );
  }

  @override
  String toString() {
    return 'TripAttendanceRecord(studentId: $studentId, studentName: $studentName, '
        'stopId: $stopId, status: $status, boardedAt: $boardedAt, '
        'deboardedAt: $deboardedAt, markedBy: $markedBy, markedVia: $markedVia)';
  }
}
