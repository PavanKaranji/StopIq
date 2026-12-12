import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/features/admin/domain/student_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/route_model.dart';
import 'package:stopiq_transport/src/features/driver/domain/trip_model.dart';
import 'package:stopiq_transport/src/features/driver/data/driver_repository.dart';
import 'package:stopiq_transport/src/features/driver/domain/trip_attendance_model.dart';
import 'package:stopiq_transport/src/features/driver/presentation/driver_providers.dart';

/// Exposes the active tripId (generated when the driver starts a trip).
final activeTripIdProvider = StateProvider.autoDispose<String?>((ref) => null);

/// Exposes the active trip type ('pickup' or 'drop').
final activeTripTypeProvider = StateProvider.autoDispose<String>(
  (ref) => 'pickup',
);

/// Before start, show the selected schedule; active trips use their frozen server geometry.
RouteModel routeForDirection(Map<String, dynamic> data, String type) {
  final pm = data['pmStops'] as List?;
  return RouteModel.fromJson({
    ...data,
    if (type == 'drop' && pm != null && pm.isNotEmpty) ...{
      'stops': pm,
      'polyline': (data['polyline'] as List? ?? []).reversed.toList(),
    },
  });
}

/// Streams the active route document assigned to the driver's bus.
final driverRouteProvider = StreamProvider.autoDispose<RouteModel?>((ref) {
  if (ref.watch(userProfileProvider).asData?.value?.role != 'driver') {
    return Stream.value(null);
  }
  final busAsync = ref.watch(driverAssignedBusProvider);
  final routeId = busAsync.value?.routeId;
  if (routeId == null) return Stream.value(null);

  final firestore = ref.watch(firestoreProvider);
  final userProfile = ref.watch(userProfileProvider).asData?.value;
  final schoolId =
      userProfile?.scopePath ??
      (throw StateError('Sign in with transport claims'));

  final activeId = ref.watch(activeTripIdProvider);
  final type = ref.watch(activeTripTypeProvider);
  if (activeId != null) {
    return firestore
        .doc('$schoolId/trips/$activeId')
        .snapshots()
        .scoped(ref.watch(scopedListenersProvider))
        .map((snap) {
          final data = snap.data();
          return data == null
              ? null
              : RouteModel.fromJson({
                  ...data,
                  'schoolId': userProfile!.branchId,
                  'name': data['routeName'] ?? routeId,
                });
        });
  }
  return firestore
      .doc(schoolId)
      .collection('routes')
      .doc(routeId)
      .snapshots()
      .scoped(ref.watch(scopedListenersProvider))
      .map(
        (snap) => snap.exists ? routeForDirection(snap.data()!, type) : null,
      );
});

/// Streams active trip in progress for the bus.
final activeTripStreamProvider = StreamProvider.autoDispose<TripModel?>((ref) {
  final profile = ref.watch(userProfileProvider).asData?.value;
  final tripId = ref.watch(driverAssignedBusProvider).value?.activeTripId;
  if (profile?.role != 'driver' || tripId == null) return Stream.value(null);
  return ref
      .watch(firestoreProvider)
      .doc('${profile!.scopePath}/trips/$tripId')
      .snapshots()
      .scoped(ref.watch(scopedListenersProvider))
      .map((s) => s.exists ? TripModel.fromJson(s.data()!) : null);
});

/// Watches students assigned to the active driver's bus.
final driverStudentsProvider = StreamProvider.autoDispose<List<StudentModel>>((
  ref,
) {
  if (ref.watch(userProfileProvider).asData?.value?.role != 'driver') {
    return Stream.value([]);
  }
  final firestore = ref.watch(firestoreProvider);
  final userProfile = ref.watch(userProfileProvider).asData?.value;
  final schoolId =
      userProfile?.scopePath ??
      (throw StateError('Sign in with transport claims'));

  final busAsync = ref.watch(driverAssignedBusProvider);
  final busId = busAsync.value?.busId;
  if (busId == null) return Stream.value([]);
  final activeId = ref.watch(activeTripIdProvider);
  if (activeId != null) {
    return firestore
        .doc('$schoolId/trips/$activeId')
        .collection('attendance')
        .where('driverId', isEqualTo: userProfile!.uid)
        .snapshots()
        .scoped(ref.watch(scopedListenersProvider))
        .map(
          (snapshot) => snapshot.docs.map((d) {
            final row = d.data();
            return StudentModel(
              studentId: d.id,
              schoolId: userProfile.branchId,
              name: row['studentName'] as String,
              photoUrl: row['photoUrl'] as String?,
              parentId: (row['guardianUids'] as List).isEmpty
                  ? ''
                  : (row['guardianUids'] as List).first as String,
              busId: busId,
              defaultStopId: row['stopId'] as String,
            );
          }).toList(),
        );
  }

  return firestore
      .doc(schoolId)
      .collection('students')
      .where('busId', isEqualTo: busId)
      .where('driverId', isEqualTo: userProfile!.uid)
      .snapshots()
      .scoped(ref.watch(scopedListenersProvider))
      .map((snapshot) {
        final list = snapshot.docs
            .map((doc) => StudentModel.fromJson(doc.data()))
            .toList();
        list.sort((a, b) => a.name.compareTo(b.name));
        return list;
      });
});

/// Watches live trip attendance records for the active trip using its scoped roster collection.
final tripAttendanceProvider =
    StreamProvider.autoDispose<Map<String, TripAttendanceRecord>>((ref) {
      final tripId = ref.watch(activeTripIdProvider);
      if (tripId == null ||
          ref.watch(userProfileProvider).asData?.value?.role != 'driver') {
        return Stream.value({});
      }
      return ref
          .watch(driverRepositoryProvider)
          .watchTripAttendance(tripId)
          .scoped(ref.watch(scopedListenersProvider))
          .map(
            (data) => data.map(
              (key, value) =>
                  MapEntry(key, TripAttendanceRecord.fromJson(value)),
            ),
          );
    });

/// Controller to mark student attendance status using batched and individual operations.
class TripAttendanceController {
  final DriverRepository _repository;
  final String _driverUid;

  TripAttendanceController(this._repository, this._driverUid);

  Future<void> boardAllAtStop({
    required String tripId,
    required String stopId,
    required List<StudentModel> students,
  }) async {
    final studentList = students
        .map((s) => {'studentId': s.studentId, 'studentName': s.name})
        .toList();

    await _repository.markStopBoardingBulk(
      tripId: tripId,
      stopId: stopId,
      students: studentList,
      driverId: _driverUid,
    );
  }

  Future<void> deboardAllAtStop({
    required String tripId,
    required String stopId,
    required List<StudentModel> students,
  }) async {
    final studentList = students
        .map((s) => {'studentId': s.studentId, 'studentName': s.name})
        .toList();

    await _repository.markStopDeboardingBulk(
      tripId: tripId,
      stopId: stopId,
      students: studentList,
      driverId: _driverUid,
    );
  }

  Future<void> toggleIndividual({
    required String tripId,
    required String stopId,
    required String studentId,
    required String studentName,
    required String status,
    String? expectedStatus,
  }) async {
    await _repository.markStudentIndividual(
      tripId: tripId,
      stopId: stopId,
      studentId: studentId,
      studentName: studentName,
      status: status,
      expectedStatus: expectedStatus,
      driverId: _driverUid,
    );
  }
}

final tripAttendanceControllerProvider = Provider<TripAttendanceController>((
  ref,
) {
  final repository = ref.watch(driverRepositoryProvider);
  final userProfile = ref.watch(userProfileProvider).asData?.value;
  final driverUid = userProfile?.uid ?? (throw StateError('Sign in first'));

  return TripAttendanceController(repository, driverUid);
});

/// Deprecated: use [tripAttendanceProvider] instead. Added for widget test compatibility.
@Deprecated('Use tripAttendanceProvider')
final attendanceStreamProvider = tripAttendanceProvider;
