import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../integration/tenant_context.dart';
import '../core/firebase/firebase_providers.dart';

class LiveTripPosition {
  final double lat, lng, speed, heading;
  final int ts, estimatedDelayMinutes;
  final String status;
  const LiveTripPosition({
    required this.lat,
    required this.lng,
    required this.speed,
    required this.heading,
    required this.ts,
    required this.status,
    this.estimatedDelayMinutes = 0,
  });
  factory LiveTripPosition.fromJson(Map<Object?, Object?> data) =>
      LiveTripPosition(
        lat: (data['lat'] as num).toDouble(),
        lng: (data['lng'] as num).toDouble(),
        speed: (data['speed'] as num).toDouble(),
        heading: (data['heading'] as num).toDouble(),
        ts: ((data['capturedAt'] ?? data['ts']) as num).toInt(),
        status: data['status'] as String,
        estimatedDelayMinutes: (data['estimatedDelayMinutes'] as num? ?? 0)
            .toInt(),
      );
}

/// Telemetry only. The server exclusively creates/revokes the sibling access grant.
class LiveTripRepository {
  final FirebaseDatabase database;
  final ScopedListeners? listeners;
  LiveTripRepository(this.database, {this.listeners});
  Stream<DatabaseEvent> _events(DatabaseReference ref) =>
      listeners == null ? ref.onValue : listeners!.watch(() => ref.onValue);
  DatabaseReference _position(String tenantId, String tripId) {
    final id = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
    if (!id.hasMatch(tenantId) || !id.hasMatch(tripId)) {
      throw ArgumentError('Invalid trip scope');
    }
    return database.ref('liveTrips/$tenantId/$tripId/position');
  }

  Stream<LiveTripPosition?> watchPosition(String tenantId, String tripId) =>
      _events(_position(tenantId, tripId)).map(
        (event) => event.snapshot.value == null
            ? null
            : LiveTripPosition.fromJson(
                Map<Object?, Object?>.from(event.snapshot.value as Map),
              ),
      );
  Stream<Map<String, dynamic>> watchEtas(String tenantId, String tripId) =>
      _events(
        _position(tenantId, tripId).parent!.child('eta'),
      ).map((e) => Map<String, dynamic>.from(e.snapshot.value as Map? ?? {}));
  Future<void> writePosition(
    TenantContext scope,
    String tripId, {
    required double lat,
    required double lng,
    double speed = 0,
    double heading = 0,
    required String status,
    int estimatedDelayMinutes = 0,
  }) async {
    if (scope.role != 'driver') throw StateError('Driver scope required');
    await _position(scope.tenantId, tripId).set({
      'tenantId': scope.tenantId,
      'branchId': scope.branchId,
      'tripId': tripId,
      'lat': lat,
      'lng': lng,
      'speed': speed,
      'heading': heading,
      'ts': ServerValue.timestamp,
      'status': status,
      'estimatedDelayMinutes': estimatedDelayMinutes,
    });
  }
}

final liveTripRepositoryProvider = Provider<LiveTripRepository>(
  (ref) => LiveTripRepository(
    ref.watch(realtimeProvider),
    listeners: ref.watch(scopedListenersProvider),
  ),
);
final liveTripPositionProvider = StreamProvider.autoDispose
    .family<LiveTripPosition?, String>((ref, tripId) async* {
      final scope = await ref.watch(tenantContextProvider.future);
      if (scope == null) throw StateError('Sign in first');
      yield* ref
          .watch(liveTripRepositoryProvider)
          .watchPosition(scope.tenantId, tripId);
    });
