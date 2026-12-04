import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:stopiq_transport/src/core/models/user_profile.dart';
import 'package:stopiq_transport/src/features/admin/domain/bus_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/driver_invite_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/parent_invite_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/route_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/student_model.dart';
import 'package:stopiq_transport/src/features/driver/domain/route_submission_model.dart';

class AdminRepository {
  final FirebaseFirestore _firestore;
  final String _schoolId;

  final String uid;
  final FirebaseFunctions functions;
  AdminRepository(this._firestore, this._schoolId, this.uid, this.functions);
  Map<String, dynamic> stamped(Map<String, dynamic> data) => {
    ...data,
    'tenantId': _schoolId.split('/')[1],
    'branchId': _schoolId.split('/')[3],
    'schoolId': _schoolId.split('/')[3],
  };

  /// Convenience getter for the school document reference.
  DocumentReference<Map<String, dynamic>> get _schoolRef =>
      _firestore.doc(_schoolId);

  // ── Route Management ───────────────────────────────────────────────────

  Stream<List<RouteModel>> watchRoutes() {
    return _firestore
        .doc(_schoolId)
        .collection('routes')
        .limit(50)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => RouteModel.fromJson(doc.data()))
              .toList();
        });
  }

  Future<void> saveRoute(RouteModel route) async {
    await _firestore
        .doc(_schoolId)
        .collection('routes')
        .doc(route.routeId)
        .set(stamped(route.toJson()), SetOptions(merge: true));
  }

  // ── Bus Management ─────────────────────────────────────────────────────

  Stream<List<BusModel>> watchBuses() {
    return _firestore
        .doc(_schoolId)
        .collection('buses')
        .limit(50)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => BusModel.fromJson(doc.data()))
              .toList();
        });
  }

  Future<void> saveBus(BusModel bus) async {
    await _firestore
        .doc(_schoolId)
        .collection('buses')
        .doc(bus.busId)
        .set(stamped(bus.toJson()));
  }

  Future<void> assignDriverAndRoute({
    required String busId,
    String? driverId,
    String? routeId,
  }) async {
    await _firestore.doc(_schoolId).collection('buses').doc(busId).update({
      'driverId': driverId,
      'routeId': routeId,
    });
  }

  // ── Student Management ─────────────────────────────────────────────────

  Stream<List<StudentModel>> watchStudents() {
    return _firestore
        .doc(_schoolId)
        .collection('students')
        .limit(50)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => StudentModel.fromJson(doc.data()))
              .toList();
        });
  }

  Future<void> saveStudent(StudentModel student) async {
    // TODO(M3+): select ERP students; never create an authoritative local copy.
    throw StateError(
      'Students must come from VidyaNexus. Manual creation is disabled.',
    );
  }

  // ── User Lookups (Drivers & Parents) ───────────────────────────────────

  Stream<List<UserProfile>> watchDrivers() {
    return _schoolRef
        .collection('users')
        .where('role', isEqualTo: 'driver')
        .limit(50)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            // Safe parsing handling Timestamps
            final data = Map<String, dynamic>.from(doc.data());
            if (data['createdAt'] is Timestamp) {
              data['createdAt'] = (data['createdAt'] as Timestamp)
                  .toDate()
                  .toIso8601String();
            }
            if (data['updatedAt'] is Timestamp) {
              data['updatedAt'] = (data['updatedAt'] as Timestamp)
                  .toDate()
                  .toIso8601String();
            }
            return UserProfile.fromJson(data);
          }).toList();
        });
  }

  Stream<List<UserProfile>> watchParents() {
    return _schoolRef
        .collection('users')
        .where('role', isEqualTo: 'parent')
        .limit(50)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            final data = Map<String, dynamic>.from(doc.data());
            if (data['createdAt'] is Timestamp) {
              data['createdAt'] = (data['createdAt'] as Timestamp)
                  .toDate()
                  .toIso8601String();
            }
            if (data['updatedAt'] is Timestamp) {
              data['updatedAt'] = (data['updatedAt'] as Timestamp)
                  .toDate()
                  .toIso8601String();
            }
            return UserProfile.fromJson(data);
          }).toList();
        });
  }

  // ── Guided Creation Flow Methods ─────────────────────────────────────

  /// Create a new bus document. Returns the generated busId.
  Future<String> createBus(BusModel bus) async {
    final docRef = _schoolRef.collection('buses').doc(bus.busId);
    await _firestore.runTransaction((tx) async {
      final existing = await tx.get(docRef);
      if (existing.exists) {
        if (existing.data()?['activeTripId'] != null) {
          throw StateError('End the active trip before editing the vehicle');
        }
        tx.update(docRef, {
          'plateNumber': bus.plateNumber,
          'capacity': bus.capacity,
        });
      } else {
        tx.set(docRef, stamped(bus.toJson()));
      }
    });
    return bus.busId;
  }

  Future<void> prepareRouteBus(BusModel bus, RouteModel route) async {
    final busRef = _schoolRef.collection('buses').doc(bus.busId);
    final routeRef = _schoolRef.collection('routes').doc(route.routeId);
    await _firestore.runTransaction((tx) async {
      final existingBus = await tx.get(busRef),
          existingRoute = await tx.get(routeRef);
      if (existingBus.data()?['activeTripId'] != null) {
        throw StateError('End the active trip before editing');
      }
      if (existingBus.exists) {
        tx.update(busRef, {
          'plateNumber': bus.plateNumber,
          'capacity': bus.capacity,
        });
      } else {
        tx.set(busRef, stamped(bus.toJson()));
      }
      if (!existingRoute.exists) {
        tx.set(routeRef, stamped(route.toJson()));
      }
    });
  }

  /// Update an existing bus document.
  Future<void> updateBus(BusModel bus) async {
    await _schoolRef.collection('buses').doc(bus.busId).update({
      'plateNumber': bus.plateNumber,
      'capacity': bus.capacity,
    });
  }

  /// Create a new route with routeSetupStatus = 'draft'. Returns the routeId.
  Future<String> createRoute(RouteModel route) async {
    final docRef = _schoolRef.collection('routes').doc(route.routeId);
    await docRef.set(stamped(route.toJson()), SetOptions(merge: true));
    return route.routeId;
  }

  /// Update route stops and set routeSetupStatus to 'stops_added'.
  Future<void> updateRouteStops(String routeId, List<RouteStop> stops) async {
    await _schoolRef.collection('routes').doc(routeId).update({
      'stops': stops.map((s) => s.toJson()).toList(),
      'routeSetupStatus': 'stops_added',
    });
  }

  /// Link a bus and optionally a driver to a route. Sets status to 'driver_assigned'.
  Future<void> linkBusAndDriverToRoute(
    String routeId,
    String busId,
    String? driverId,
  ) async {
    final batch = _firestore.batch();

    // Update route
    batch.update(_schoolRef.collection('routes').doc(routeId), {
      'busId': busId,
      'driverId': driverId,
      'routeSetupStatus': 'driver_assigned',
    });

    // Update bus with route and driver assignment
    final busUpdates = <String, dynamic>{'routeId': routeId};
    if (driverId != null) busUpdates['driverId'] = driverId;
    batch.update(_schoolRef.collection('buses').doc(busId), busUpdates);

    await batch.commit();
  }

  /// Assign students to stops via batched write (chunks of 500).
  Future<void> assignStudentsToRoute(
    String routeId,
    List<StudentModel> students,
  ) async {
    // TODO(M3+): ERP class-list assignment through the StudentTransport connector.
    throw StateError(
      'Import ERP student references through the transport integration; CSV master creation is disabled.',
    );
  }

  /// Create parent invite records via batched write.
  Future<void> createParentInvites(List<ParentInvite> invites) async {
    final invitesRef = _schoolRef.collection('parentInvites');
    for (var i = 0; i < invites.length; i += 500) {
      final batch = _firestore.batch();
      final chunk = invites.sublist(i, (i + 500).clamp(0, invites.length));
      for (final invite in chunk) {
        batch.set(invitesRef.doc(invite.inviteId), stamped(invite.toJson()));
      }
      await batch.commit();
    }
  }

  /// Create a driver invite record.
  Future<String> createDriverInvite(DriverInvite invite) async {
    await _schoolRef
        .collection('driverInvites')
        .doc(invite.inviteId)
        .set(stamped({...invite.toJson(), 'createdBy': uid}));
    return invite.inviteId;
  }

  /// Update routeSetupStatus for a route.
  Future<void> updateRouteSetupStatus(String routeId, String newStatus) async {
    await _schoolRef.collection('routes').doc(routeId).update({
      'routeSetupStatus': newStatus,
    });
  }

  /// Activate a route (sets status to 'active'). Validates all prior steps.
  Future<void> activateRoute(String routeId) async {
    final doc = await _schoolRef.collection('routes').doc(routeId).get();
    if (!doc.exists) throw Exception('Route not found');
    final data = doc.data()!;

    if (data['busId'] == null) throw Exception('No bus assigned');
    if (data['driverId'] == null) throw Exception('No driver assigned');
    final roster = await _schoolRef
        .collection('students')
        .where('busId', isEqualTo: data['busId'])
        .limit(1)
        .get();
    if (roster.docs.isEmpty) throw StateError('No ERP student roster assigned');
    if ((data['stops'] as List?)?.isEmpty ?? true) {
      throw Exception('No stops defined');
    }

    await _schoolRef.collection('routes').doc(routeId).update({
      'routeSetupStatus': 'active',
    });
  }

  /// Stream pending submissions for review.
  Stream<List<RouteSubmission>> watchPendingSubmissions() {
    return _schoolRef
        .collection('routeSubmissions')
        .where('status', isEqualTo: 'pending_approval')
        .limit(50)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => RouteSubmission.fromJson(doc.data()))
              .toList(),
        );
  }

  /// Update route submission status, optionally with edited stops and review notes.
  Future<void> updateSubmissionReview(
    String submissionId, {
    required String status,
    List<Map<String, dynamic>>? editedStops,
    String? reviewNotes,
  }) async {
    await functions.httpsCallable('reviewRouteSubmission').call({
      'submissionId': submissionId,
      'status': status,
      'stops': editedStops,
      'reviewNotes': reviewNotes,
    });
  }
}
