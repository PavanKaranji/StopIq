import 'package:cloud_firestore/cloud_firestore.dart';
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
final parentChildrenProvider = StreamProvider.autoDispose<List<StudentModel>>((
  ref,
) async* {
  final owner = ref.watch(scopedListenersProvider);
  var disposed = false;
  ref.onDispose(() => disposed = true);
  final scope = await ref.watch(tenantContextProvider.future);
  if (disposed) return;
  if (scope == null || scope.role != 'parent' || owner.paused) {
    yield [];
    return;
  }
  yield* ref.watch(parentRepositoryProvider).watchChildren(scope).scoped(owner);
});
final selectedChildIdProvider = StateProvider<String?>((ref) => null);
final parentSelectedChildProvider = Provider.autoDispose<StudentModel?>((ref) {
  final children = ref.watch(parentChildrenProvider).asData?.value ?? [];
  final id = ref.watch(selectedChildIdProvider);
  if (children.isEmpty) return null;
  return children.firstWhere(
    (s) => s.studentId == id,
    orElse: () => children.first,
  );
});
final parentBusMetadataProvider = StreamProvider.autoDispose
    .family<BusModel?, String>((ref, busId) {
      final profile = ref.watch(userProfileProvider).asData?.value;
      if (profile?.role != 'parent' || busId.isEmpty) return Stream.value(null);
      return ref
          .watch(firestoreProvider)
          .collection('${profile!.scopePath}/buses')
          .where('guardianUids', arrayContains: profile.uid)
          .snapshots()
          .scoped(ref.watch(scopedListenersProvider))
          .map((s) {
            final matching = s.docs.where((doc) => doc.id == busId);
            return matching.isEmpty
                ? null
                : BusModel.fromJson(matching.first.data());
          });
    });

/// Resource-filtered query: a missing/unassigned trip yields no result, not a
/// forbidden document read. RTDB access is published before in_progress.
final parentReadableTripProvider = StreamProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, busId) {
      final profile = ref.watch(userProfileProvider).asData?.value;
      final tripId = ref
          .watch(parentBusMetadataProvider(busId))
          .asData
          ?.value
          ?.activeTripId;
      if (profile?.role != 'parent' || tripId == null) {
        return Stream.value(null);
      }
      return ref
          .watch(firestoreProvider)
          .collection('${profile!.scopePath}/trips')
          .where('guardianUids', arrayContains: profile.uid)
          .where('status', isEqualTo: 'in_progress')
          .snapshots()
          .scoped(ref.watch(scopedListenersProvider))
          .map((s) {
            final matching = s.docs.where((doc) => doc.id == tripId);
            return matching.isEmpty
                ? null
                : {...matching.first.data(), 'tripId': matching.first.id};
          });
    });

final activeBusLocationStreamProvider = StreamProvider.autoDispose
    .family<BusModel?, String>((ref, busId) {
      final metadata = ref.watch(parentBusMetadataProvider(busId));
      if (metadata.hasError) {
        return Stream.error(metadata.error!, metadata.stackTrace);
      }
      if (metadata.isLoading) return const Stream.empty();
      final bus = metadata.value;
      final profile = ref.watch(userProfileProvider).asData?.value;
      final trip = ref.watch(parentReadableTripProvider(busId));
      if (trip.hasError) return Stream.error(trip.error!, trip.stackTrace);
      if (bus == null ||
          profile?.role != 'parent' ||
          trip.asData?.value?['status'] != 'in_progress') {
        return Stream.value(bus);
      }
      return ref
          .watch(liveTripRepositoryProvider)
          .watchPosition(
            profile!.tenantId,
            trip.asData!.value!['tripId'] as String,
          )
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

final parentEtasStreamProvider = StreamProvider.autoDispose
    .family<List<StopEta>, String>((ref, busId) {
      final profile = ref.watch(userProfileProvider).asData?.value;
      final trip = ref.watch(parentReadableTripProvider(busId));
      if (trip.hasError) return Stream.error(trip.error!, trip.stackTrace);
      if (profile?.role != 'parent' ||
          trip.asData?.value?['status'] != 'in_progress') {
        return Stream.value([]);
      }
      final tripId = trip.asData!.value!['tripId'] as String;
      return ref
          .watch(liveTripRepositoryProvider)
          .watchEtas(profile!.tenantId, tripId)
          .map(
            (data) => (data['stops'] as Map? ?? {}).values
                .map(
                  (v) => StopEta.fromJson(Map<String, dynamic>.from(v as Map)),
                )
                .toList(),
          );
    });
final parentRouteProvider = StreamProvider.autoDispose<RouteModel?>((ref) {
  final child = ref.watch(parentSelectedChildProvider);
  if (child == null) return Stream.value(null);
  final bus = ref.watch(parentBusMetadataProvider(child.busId)).value;
  final profile = ref.watch(userProfileProvider).asData?.value;
  if (bus?.routeId == null || profile?.role != 'parent') {
    return Stream.value(null);
  }
  return ref
      .watch(firestoreProvider)
      .collection('${profile!.scopePath}/routes')
      .where('guardianUids', arrayContains: profile.uid)
      .snapshots()
      .scoped(ref.watch(scopedListenersProvider))
      .map((s) {
        final matching = s.docs.where((doc) => doc.id == bus!.routeId);
        return matching.isEmpty
            ? null
            : RouteModel.fromJson(matching.first.data());
      });
});

/// Streams override requests submitted by this parent user.
final parentOverridesProvider = StreamProvider.autoDispose<List<StopOverride>>((
  ref,
) {
  if (ref.watch(userProfileProvider).asData?.value?.role != 'parent') {
    return Stream.value([]);
  }
  final firestore = ref.watch(firestoreProvider);
  final userProfile = ref.watch(userProfileProvider).asData?.value;
  final schoolId =
      userProfile?.scopePath ??
      (throw StateError('Sign in with transport claims'));
  final parentUid = userProfile?.uid ?? '';

  return firestore
      .doc(schoolId)
      .collection('overrides')
      .where('parentId', isEqualTo: parentUid)
      .snapshots()
      .scoped(ref.watch(scopedListenersProvider))
      .map((snapshot) {
        return snapshot.docs
            .map((doc) => StopOverride.fromJson(doc.data()))
            .toList();
      });
});

final parentChildAttendanceProvider =
    StreamProvider.autoDispose<Map<String, dynamic>?>((ref) {
      final child = ref.watch(parentSelectedChildProvider),
          profile = ref.watch(userProfileProvider).asData?.value;
      if (child == null || profile?.role != 'parent') return Stream.value(null);
      final bus = ref.watch(parentBusMetadataProvider(child.busId)).value;
      final tripId = bus?.activeTripId ?? bus?.lastTripId;
      if (tripId == null) return Stream.value(null);
      return ref
          .watch(firestoreProvider)
          .collection('${profile!.scopePath}/trips/$tripId/attendance')
          .where(FieldPath.documentId, isEqualTo: child.studentId)
          .where('guardianUids', arrayContains: profile.uid)
          .snapshots()
          .scoped(ref.watch(scopedListenersProvider))
          .map((s) => s.docs.isEmpty ? null : s.docs.first.data());
    });
