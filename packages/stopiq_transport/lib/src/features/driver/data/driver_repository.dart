import '../../../live/live_trip_repository.dart';
import '../../../integration/tenant_context.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:stopiq_transport/src/core/models/user_profile.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:stopiq_transport/src/features/driver/domain/route_submission_model.dart';

class DriverConfig {
  final double movementThresholdMeters;
  final int heartbeatIntervalSeconds;
  final double geofenceRadiusMeters;
  final int trafficDetectionMinutes;

  const DriverConfig({
    required this.movementThresholdMeters,
    required this.heartbeatIntervalSeconds,
    required this.geofenceRadiusMeters,
    required this.trafficDetectionMinutes,
  });

  factory DriverConfig.defaultConfig() {
    return const DriverConfig(
      movementThresholdMeters: 100.0,
      heartbeatIntervalSeconds: 120,
      geofenceRadiusMeters: 100.0,
      trafficDetectionMinutes: 3,
    );
  }

  factory DriverConfig.fromJson(Map<String, dynamic> json) {
    return DriverConfig(
      movementThresholdMeters:
          (json['movementThresholdMeters'] as num?)?.toDouble() ?? 100.0,
      heartbeatIntervalSeconds:
          (json['heartbeatIntervalSeconds'] as num?)?.toInt() ?? 120,
      geofenceRadiusMeters:
          (json['geofenceRadiusMeters'] as num?)?.toDouble() ?? 100.0,
      trafficDetectionMinutes:
          (json['trafficDetectionMinutes'] as num?)?.toInt() ?? 3,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'movementThresholdMeters': movementThresholdMeters,
      'heartbeatIntervalSeconds': heartbeatIntervalSeconds,
      'geofenceRadiusMeters': geofenceRadiusMeters,
      'trafficDetectionMinutes': trafficDetectionMinutes,
    };
  }
}

class DriverRepository {
  final FirebaseFirestore firestore;
  final UserProfile profile;
  final String busId;
  final FirebaseFunctions functions;
  final FirebaseDatabase realtime;
  String? currentTripId;
  String newCommandId() => firestore.collection('_ids').doc().id;
  DriverRepository(
    this.firestore,
    this.profile,
    this.busId,
    this.functions,
    this.realtime,
  );
  DocumentReference<Map<String, dynamic>> get branch =>
      firestore.doc(profile.scopePath);
  Future<Map<String, dynamic>> command(
    String name,
    Map<String, dynamic> data,
  ) async => Map<String, dynamic>.from(
    (await functions.httpsCallable(name).call(data)).data as Map,
  );
  Stream<DriverConfig> watchConfig() => branch
      .collection('config')
      .doc('default')
      .snapshots()
      .map(
        (s) => s.exists
            ? DriverConfig.fromJson(s.data()!)
            : DriverConfig.defaultConfig(),
      );
  Future<String> startTrip({
    required String routeId,
    required String driverId,
    required String type,
  }) async {
    final result = await command('startTrip', {
      'busId': busId,
      'type': type,
      'commandId': newCommandId(),
    });
    currentTripId = result['tripId'] as String;
    return currentTripId!;
  }

  Future<void> endTrip(String tripId) async {
    await command('endTrip', {'tripId': tripId});
    currentTripId = null;
  }

  Future<void> updateBusLocation({
    required double lat,
    required double lng,
    required String status,
    required int estimatedDelayMinutes,
  }) async {
    final tripId = currentTripId;
    if (tripId == null) throw StateError('No active trip');
    await LiveTripRepository(realtime).writePosition(
      TenantContext.fromClaims(profile.uid, {
        'tenantId': profile.tenantId,
        'branchId': profile.branchId,
        'role': profile.role,
      }),
      tripId,
      lat: lat,
      lng: lng,
      status: status,
      estimatedDelayMinutes: estimatedDelayMinutes,
    );
    // Legacy injected test source. Production samples use TripTracker and the durable queue.
  }

  Future<void> sendHeartbeat({
    required String status,
  }) async {} // Freshness comes from measured capture timestamps; no synthetic heartbeat.
  Future<void> updateBusStatus(String status) async {
    throw StateError('Use transactional trip commands');
  }

  Future<void> markStopBoardingBulk({
    required String tripId,
    required String stopId,
    required List<Map<String, String>> students,
    required String driverId,
  }) => _bulk(tripId, stopId, students, 'boarded');
  Future<void> markStopDeboardingBulk({
    required String tripId,
    required String stopId,
    required List<Map<String, String>> students,
    required String driverId,
  }) => _bulk(tripId, stopId, students, 'deboarded');
  Future<void> _bulk(
    String tripId,
    String stopId,
    List<Map<String, String>> students,
    String status,
  ) async {
    // Each chunk is transactional/idempotent; replaying completed chunks is a no-op.
    final commandId = newCommandId();
    for (var i = 0; i < students.length; i += 100) {
      final chunk = students.sublist(i, (i + 100).clamp(0, students.length));
      await command('markAttendance', {
        'tripId': tripId,
        'stopId': stopId,
        'studentIds': chunk.map((s) => s['studentId']).toList(),
        'status': status,
        'bulk': true,
        'commandId': '${commandId}_$i',
      });
    }
  }

  Future<void> markStudentIndividual({
    required String tripId,
    required String stopId,
    required String studentId,
    required String studentName,
    required String status,
    required String driverId,
    String? expectedStatus,
  }) async {
    await command('markAttendance', {
      'tripId': tripId,
      'stopId': stopId,
      'studentIds': [studentId],
      'status': status,
      'expectedStatus': expectedStatus,
      'bulk': false,
      'commandId': newCommandId(),
    });
  }

  Stream<Map<String, Map<String, dynamic>>> watchTripAttendance(
    String tripId,
  ) => branch
      .collection('trips')
      .doc(tripId)
      .collection('attendance')
      .where('driverId', isEqualTo: profile.uid)
      .snapshots()
      .map((s) => {for (final d in s.docs) d.id: d.data()});
  Future<void> submitRouteSubmission(RouteSubmission submission) async {
    await branch
        .collection('routeSubmissions')
        .doc(submission.submissionId)
        .set({
          ...submission.toJson(),
          'tenantId': profile.tenantId,
          'branchId': profile.branchId,
          'schoolId': profile.branchId,
          'submittedBy': profile.uid,
        });
  }

  Stream<List<RouteSubmission>> watchDriverSubmissions(String driverId) =>
      branch
          .collection('routeSubmissions')
          .where('submittedBy', isEqualTo: profile.uid)
          .orderBy('submittedAt', descending: true)
          .snapshots()
          .map(
            (s) =>
                s.docs.map((d) => RouteSubmission.fromJson(d.data())).toList(),
          );
}
