import '../data/parent_repository.dart';
import '../../../live/live_trip_repository.dart';
import 'package:stopiq_transport/src/features/admin/domain/student_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/route_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/features/admin/domain/bus_model.dart';

@immutable
class StopEta {
  final String stopId;
  final String stopName;
  final int distanceRemainingMeters;
  final int etaMinutes;
  final String etaTime;

  const StopEta({
    required this.stopId,
    required this.stopName,
    required this.distanceRemainingMeters,
    required this.etaMinutes,
    required this.etaTime,
  });

  factory StopEta.fromJson(Map<String, dynamic> json) {
    return StopEta(
      stopId: json['stopId'] as String? ?? '',
      stopName: json['stopName'] as String? ?? '',
      distanceRemainingMeters: (json['distanceRemainingMeters'] as num? ?? 0)
          .toInt(),
      etaMinutes: (json['etaMinutes'] as num? ?? 0).toInt(),
      etaTime: json['etaTime'] as String? ?? '--:--',
    );
  }
}

@immutable
class StopOverride {
  final String overrideId;
  final String studentId;
  final String studentName;
  final String parentId;
  final String parentName;
  final String date; // YYYY-MM-DD
  final String status; // 'pending' | 'approved' | 'rejected'
  final String originalStopId;
  final String overrideStopId;
  final String reason;

  const StopOverride({
    required this.overrideId,
    required this.studentId,
    required this.studentName,
    required this.parentId,
    required this.parentName,
    required this.date,
    required this.status,
    required this.originalStopId,
    required this.overrideStopId,
    required this.reason,
  });

  factory StopOverride.fromJson(Map<String, dynamic> json) {
    return StopOverride(
      overrideId: json['overrideId'] as String? ?? '',
      studentId: json['studentId'] as String? ?? '',
      studentName: json['studentName'] as String? ?? '',
      parentId: json['parentId'] as String? ?? '',
      parentName: json['parentName'] as String? ?? '',
      date: json['date'] as String? ?? '',
      status: json['status'] as String? ?? 'pending',
      originalStopId: json['originalStopId'] as String? ?? '',
      overrideStopId: json['overrideStopId'] as String? ?? '',
      reason: json['reason'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'overrideId': overrideId,
      'studentId': studentId,
      'studentName': studentName,
      'parentId': parentId,
      'parentName': parentName,
      'date': date,
      'status': status,
      'originalStopId': originalStopId,
      'overrideStopId': overrideStopId,
      'reason': reason,
    };
  }
}

final parentRepositoryProvider = Provider<ParentRepository>(
  (ref) => ParentRepository(ref.watch(firestoreProvider)),
);
final parentChildrenProvider = StreamProvider<List<StudentModel>>((ref) async* {
  final scope = await ref.watch(tenantContextProvider.future);
  if (scope == null) {
    yield [];
    return;
  }
  yield* ref.watch(parentRepositoryProvider).watchChildren(scope);
});
final selectedChildIdProvider = StateProvider<String?>((ref) => null);
final parentSelectedChildProvider = Provider<StudentModel?>((ref) {
  final children = ref.watch(parentChildrenProvider).value ?? [];
  final id = ref.watch(selectedChildIdProvider);
  if (children.isEmpty) return null;
  return children.firstWhere(
    (s) => s.studentId == id,
    orElse: () => children.first,
  );
});
final parentBusMetadataProvider = StreamProvider.family<BusModel?, String>((
  ref,
  busId,
) {
  final profile = ref.watch(userProfileProvider).value;
  if (profile == null || busId.isEmpty) return Stream.value(null);
  return ref
      .watch(firestoreProvider)
      .doc('${profile.scopePath}/buses/$busId')
      .snapshots()
      .map((s) => s.exists ? BusModel.fromJson(s.data()!) : null);
});
final activeBusLocationStreamProvider =
    StreamProvider.family<BusModel?, String>((ref, busId) {
      final metadata = ref.watch(parentBusMetadataProvider(busId));
      if (metadata.hasError) {
        return Stream.error(metadata.error!, metadata.stackTrace);
      }
      if (metadata.isLoading) return const Stream.empty();
      final bus = metadata.value;
      final profile = ref.watch(userProfileProvider).value;
      if (bus == null || profile == null || bus.activeTripId == null) {
        return Stream.value(bus);
      }
      return ref
          .watch(liveTripRepositoryProvider)
          .watchPosition(profile.tenantId, bus.activeTripId!)
          .map(
            (p) => p == null
                ? bus
                : bus.copyWith(
                    currentLat: p.lat,
                    currentLng: p.lng,
                    status: p.status,
                    estimatedDelayMinutes: p.estimatedDelayMinutes,
                  ),
          );
    });

final parentEtasStreamProvider = StreamProvider.family<List<StopEta>, String>((
  ref,
  busId,
) {
  final profile = ref.watch(userProfileProvider).value;
  final tripId = ref
      .watch(parentBusMetadataProvider(busId))
      .value
      ?.activeTripId;
  if (profile == null || tripId == null) return Stream.value([]);
  return ref
      .watch(liveTripRepositoryProvider)
      .watchEtas(profile.tenantId, tripId)
      .map(
        (data) => (data['stops'] as Map? ?? {}).values
            .map((v) => StopEta.fromJson(Map<String, dynamic>.from(v as Map)))
            .toList(),
      );
});
final parentRouteProvider = StreamProvider<RouteModel?>((ref) {
  final child = ref.watch(parentSelectedChildProvider);
  if (child == null) return Stream.value(null);
  final bus = ref.watch(parentBusMetadataProvider(child.busId)).value;
  final profile = ref.watch(userProfileProvider).value;
  if (bus?.routeId == null || profile == null) return Stream.value(null);
  return ref
      .watch(firestoreProvider)
      .doc('${profile.scopePath}/routes/${bus!.routeId}')
      .snapshots()
      .map((s) => s.exists ? RouteModel.fromJson(s.data()!) : null);
});

/// Streams override requests submitted by this parent user.
final parentOverridesProvider = StreamProvider<List<StopOverride>>((ref) {
  final firestore = ref.watch(firestoreProvider);
  final userProfile = ref.watch(userProfileProvider).value;
  final schoolId =
      userProfile?.scopePath ??
      (throw StateError('Sign in with transport claims'));
  final parentUid = userProfile?.uid ?? '';

  return firestore
      .doc(schoolId)
      .collection('overrides')
      .where('parentId', isEqualTo: parentUid)
      .snapshots()
      .map((snapshot) {
        return snapshot.docs
            .map((doc) => StopOverride.fromJson(doc.data()))
            .toList();
      });
});

final parentChildAttendanceProvider = StreamProvider<Map<String, dynamic>?>((
  ref,
) {
  final child = ref.watch(parentSelectedChildProvider),
      profile = ref.watch(userProfileProvider).value;
  if (child == null || profile == null) return Stream.value(null);
  final bus = ref.watch(parentBusMetadataProvider(child.busId)).value;
  final tripId = bus?.activeTripId ?? bus?.lastTripId;
  if (tripId == null) return Stream.value(null);
  return ref
      .watch(firestoreProvider)
      .doc('${profile.scopePath}/trips/$tripId/attendance/${child.studentId}')
      .snapshots()
      .map((s) => s.data());
});
