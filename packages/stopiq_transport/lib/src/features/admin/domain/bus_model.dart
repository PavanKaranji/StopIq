import 'package:flutter/foundation.dart';

@immutable
class BusModel {
  final String busId;
  final String? activeTripId;
  final String? lastTripId;
  final int capacity;
  final String schoolId;
  final String plateNumber;
  final String? routeId;
  final String? driverId;
  final double? currentLat;
  final double? currentLng;
  final String status;
  final int estimatedDelayMinutes;

  const BusModel({
    required this.busId,
    this.activeTripId,
    this.lastTripId,
    this.capacity = 50,
    required this.schoolId,
    required this.plateNumber,
    this.routeId,
    this.driverId,
    this.currentLat,
    this.currentLng,
    this.status = 'offline',
    this.estimatedDelayMinutes = 0,
  });

  Map<String, dynamic> toJson() {
    return {
      'busId': busId,
      'capacity': capacity,
      'schoolId': schoolId,
      'plateNumber': plateNumber,
      'routeId': routeId,
      'driverId': driverId,
      'currentLat': currentLat,
      'currentLng': currentLng,
      'status': status,
      'estimatedDelayMinutes': estimatedDelayMinutes,
    };
  }

  factory BusModel.fromJson(Map<String, dynamic> json) {
    return BusModel(
      busId: json['busId'] as String? ?? '',
      activeTripId: json['activeTripId'] as String?,
      lastTripId: json['lastTripId'] as String?,
      capacity: (json['capacity'] as num?)?.toInt() ?? 50,
      schoolId: json['schoolId'] as String? ?? '',
      plateNumber: json['plateNumber'] as String? ?? '',
      routeId: json['routeId'] as String?,
      driverId: json['driverId'] as String?,
      currentLat: (json['currentLat'] as num?)?.toDouble(),
      currentLng: (json['currentLng'] as num?)?.toDouble(),
      status: json['status'] as String? ?? 'offline',
      estimatedDelayMinutes: (json['estimatedDelayMinutes'] as num? ?? 0)
          .toInt(),
    );
  }

  BusModel copyWith({
    String? busId,
    String? schoolId,
    String? plateNumber,
    String? routeId,
    String? driverId,
    double? currentLat,
    double? currentLng,
    String? status,
    int? estimatedDelayMinutes,
  }) {
    return BusModel(
      busId: busId ?? this.busId,
      activeTripId: activeTripId,
      lastTripId: lastTripId,
      capacity: capacity,
      schoolId: schoolId ?? this.schoolId,
      plateNumber: plateNumber ?? this.plateNumber,
      routeId: routeId ?? this.routeId,
      driverId: driverId ?? this.driverId,
      currentLat: currentLat ?? this.currentLat,
      currentLng: currentLng ?? this.currentLng,
      status: status ?? this.status,
      estimatedDelayMinutes:
          estimatedDelayMinutes ?? this.estimatedDelayMinutes,
    );
  }
}
