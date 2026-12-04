import 'package:flutter/foundation.dart';

@immutable
class TripModel {
  final String tripId;
  final String busId;
  final String routeId;
  final String driverId;
  final String type; // 'pickup' | 'drop'
  final String status; // 'in_progress' | 'completed'
  final DateTime startedAt;
  final DateTime? completedAt;

  const TripModel({
    required this.tripId,
    required this.busId,
    required this.routeId,
    required this.driverId,
    required this.type,
    this.status = 'in_progress',
    required this.startedAt,
    this.completedAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'tripId': tripId,
      'busId': busId,
      'routeId': routeId,
      'driverId': driverId,
      'type': type,
      'status': status,
      'startedAt': startedAt.toIso8601String(),
      'completedAt': completedAt?.toIso8601String(),
    };
  }

  factory TripModel.fromJson(Map<String, dynamic> json) {
    return TripModel(
      tripId: json['tripId'] as String? ?? '',
      busId: json['busId'] as String? ?? '',
      routeId: json['routeId'] as String? ?? '',
      driverId: json['driverId'] as String? ?? '',
      type: json['type'] as String? ?? 'pickup',
      status: json['status'] as String? ?? 'in_progress',
      startedAt: json['startedAt'] != null
          ? DateTime.parse(json['startedAt'] as String)
          : DateTime.now(),
      completedAt: json['completedAt'] != null
          ? DateTime.parse(json['completedAt'] as String)
          : null,
    );
  }

  TripModel copyWith({
    String? tripId,
    String? busId,
    String? routeId,
    String? driverId,
    String? type,
    String? status,
    DateTime? startedAt,
    DateTime? completedAt,
  }) {
    return TripModel(
      tripId: tripId ?? this.tripId,
      busId: busId ?? this.busId,
      routeId: routeId ?? this.routeId,
      driverId: driverId ?? this.driverId,
      type: type ?? this.type,
      status: status ?? this.status,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TripModel &&
        other.tripId == tripId &&
        other.busId == busId &&
        other.routeId == routeId &&
        other.driverId == driverId &&
        other.type == type &&
        other.status == status &&
        other.startedAt == startedAt &&
        other.completedAt == completedAt;
  }

  @override
  int get hashCode {
    return Object.hash(
      tripId,
      busId,
      routeId,
      driverId,
      type,
      status,
      startedAt,
      completedAt,
    );
  }

  @override
  String toString() {
    return 'TripModel(tripId: $tripId, busId: $busId, routeId: $routeId, '
        'driverId: $driverId, type: $type, status: $status, '
        'startedAt: $startedAt, completedAt: $completedAt)';
  }
}
