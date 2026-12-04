import 'package:flutter/foundation.dart';

@immutable
class RouteStop {
  final String stopId;
  final String name;
  final double lat;
  final double lng;
  final int sequence;
  final String scheduledTime; // "HH:mm"

  const RouteStop({
    required this.stopId,
    required this.name,
    required this.lat,
    required this.lng,
    required this.sequence,
    required this.scheduledTime,
  });

  Map<String, dynamic> toJson() {
    return {
      'stopId': stopId,
      'name': name,
      'lat': lat,
      'lng': lng,
      'sequence': sequence,
      'scheduledTime': scheduledTime,
    };
  }

  factory RouteStop.fromJson(Map<String, dynamic> json) {
    return RouteStop(
      stopId: json['stopId'] as String,
      name: json['name'] as String,
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      sequence: json['sequence'] as int,
      scheduledTime: json['scheduledTime'] as String,
    );
  }
}

@immutable
class RouteModel {
  final String routeId;
  final String schoolId;
  final String name;
  final List<Map<String, double>> polyline;
  final List<RouteStop> stops;
  final String
  routeSetupStatus; // 'draft' | 'bus_added' | 'stops_added' | 'driver_assigned' | 'students_assigned' | 'active'
  final String? busId;
  final String? driverId;

  const RouteModel({
    required this.routeId,
    required this.schoolId,
    required this.name,
    required this.polyline,
    required this.stops,
    this.routeSetupStatus = 'draft',
    this.busId,
    this.driverId,
  });

  Map<String, dynamic> toJson() {
    return {
      'routeId': routeId,
      'schoolId': schoolId,
      'name': name,
      'polyline': polyline,
      'stops': stops.map((s) => s.toJson()).toList(),
      'routeSetupStatus': routeSetupStatus,
      'busId': busId,
      'driverId': driverId,
    };
  }

  factory RouteModel.fromJson(Map<String, dynamic> json) {
    final polyRaw = json['polyline'] as List<dynamic>? ?? [];
    final poly = polyRaw.map((p) {
      final m = Map<String, dynamic>.from(p as Map);
      return {
        'lat': (m['lat'] as num).toDouble(),
        'lng': (m['lng'] as num).toDouble(),
      };
    }).toList();

    final stopsRaw = json['stops'] as List<dynamic>? ?? [];
    final stopsList =
        stopsRaw
            .map((s) => RouteStop.fromJson(Map<String, dynamic>.from(s as Map)))
            .toList()
          ..sort((a, b) => a.sequence.compareTo(b.sequence));

    return RouteModel(
      routeId: json['routeId'] as String,
      schoolId: json['schoolId'] as String,
      name: json['name'] as String,
      polyline: poly,
      stops: stopsList,
      // Backward compat: existing live routes won't have this field,
      // so default to 'active' when missing in Firestore.
      routeSetupStatus: json['routeSetupStatus'] as String? ?? 'active',
      busId: json['busId'] as String?,
      driverId: json['driverId'] as String?,
    );
  }

  RouteModel copyWith({
    String? routeId,
    String? schoolId,
    String? name,
    List<Map<String, double>>? polyline,
    List<RouteStop>? stops,
    String? routeSetupStatus,
    String? busId,
    String? driverId,
  }) {
    return RouteModel(
      routeId: routeId ?? this.routeId,
      schoolId: schoolId ?? this.schoolId,
      name: name ?? this.name,
      polyline: polyline ?? this.polyline,
      stops: stops ?? this.stops,
      routeSetupStatus: routeSetupStatus ?? this.routeSetupStatus,
      busId: busId ?? this.busId,
      driverId: driverId ?? this.driverId,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RouteModel &&
        other.routeId == routeId &&
        other.schoolId == schoolId &&
        other.name == name &&
        listEquals(other.polyline, polyline) &&
        listEquals(other.stops, stops) &&
        other.routeSetupStatus == routeSetupStatus &&
        other.busId == busId &&
        other.driverId == driverId;
  }

  @override
  int get hashCode {
    return Object.hash(
      routeId,
      schoolId,
      name,
      polyline,
      stops,
      routeSetupStatus,
      busId,
      driverId,
    );
  }

  @override
  String toString() {
    return 'RouteModel(routeId: $routeId, schoolId: $schoolId, name: $name, '
        'polyline: ${polyline.length} points, stops: ${stops.length}, '
        'routeSetupStatus: $routeSetupStatus, busId: $busId, driverId: $driverId)';
  }
}
