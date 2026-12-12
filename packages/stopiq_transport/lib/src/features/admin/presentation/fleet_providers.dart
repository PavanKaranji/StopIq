import '../../../live/live_trip_repository.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/features/admin/domain/bus_model.dart';
import 'package:stopiq_transport/src/features/parent/presentation/parent_providers.dart';

/// Streams all active buses (status != 'offline') for the school.
final adminFleetMetadataProvider = StreamProvider.autoDispose<List<BusModel>>((
  ref,
) {
  if (ref.watch(userProfileProvider).asData?.value?.role != 'transport_admin') {
    return Stream.value([]);
  }
  final firestore = ref.watch(firestoreProvider);
  final userProfile = ref.watch(userProfileProvider).asData?.value;
  final schoolId =
      userProfile?.scopePath ??
      (throw StateError('Sign in with transport claims'));

  return firestore
      .doc(schoolId)
      .collection('buses')
      .where('status', isNotEqualTo: 'offline')
      .limit(50)
      .snapshots()
      .scoped(ref.watch(scopedListenersProvider))
      .map((snapshot) {
        return snapshot.docs
            .map((doc) => BusModel.fromJson(doc.data()))
            .toList();
      });
});

/// Keep the existing fleet presentation live while telemetry moves to RTDB.
final adminActiveBusesStreamProvider =
    StreamProvider.autoDispose<List<BusModel>>((ref) {
      final metadata = ref.watch(adminFleetMetadataProvider);
      if (metadata.hasError) return Stream.error(metadata.error!);
      final buses = metadata.value ?? [];
      final profile = ref.watch(userProfileProvider).asData?.value;
      if (profile?.role != 'transport_admin' || buses.isEmpty) {
        return Stream.value([]);
      }
      final values = {for (final bus in buses) bus.busId: bus};
      final controller = StreamController<List<BusModel>>();
      final subscriptions = <StreamSubscription<dynamic>>[];
      controller.onListen = () {
        controller.add(values.values.toList());
        for (final bus in buses.where((b) => b.activeTripId != null)) {
          subscriptions.add(
            ref
                .read(liveTripRepositoryProvider)
                .watchPosition(profile!.tenantId, bus.activeTripId!)
                .listen((position) {
                  if (position != null) {
                    values[bus.busId] = bus.copyWith(
                      currentLat: position.lat,
                      currentLng: position.lng,
                      status: position.status,
                      estimatedDelayMinutes: position.estimatedDelayMinutes,
                    );
                    controller.add(values.values.toList());
                  }
                }, onError: controller.addError),
          );
        }
      };
      controller.onCancel = () async {
        for (final sub in subscriptions) {
          await sub.cancel();
        }
      };
      return controller.stream;
    });

/// Streams all pending stop override requests for the school.
final adminPendingOverridesStreamProvider =
    StreamProvider.autoDispose<List<StopOverride>>((ref) {
      if (ref.watch(userProfileProvider).asData?.value?.role !=
          'transport_admin') {
        return Stream.value([]);
      }
      final firestore = ref.watch(firestoreProvider);
      final userProfile = ref.watch(userProfileProvider).asData?.value;
      final schoolId =
          userProfile?.scopePath ??
          (throw StateError('Sign in with transport claims'));

      return firestore
          .doc(schoolId)
          .collection('overrides')
          .where('status', isEqualTo: 'pending')
          .limit(50)
          .snapshots()
          .scoped(ref.watch(scopedListenersProvider))
          .map((snapshot) {
            return snapshot.docs
                .map((doc) => StopOverride.fromJson(doc.data()))
                .toList();
          });
    });

/// Controller to handle override approval actions.
class OverrideApprovalController {
  final Ref _ref;

  OverrideApprovalController(this._ref);

  Future<void> resolveOverride({
    required String overrideId,
    required String status, // 'approved' | 'rejected'
    required String studentId,
    required String? overrideStopId,
  }) async {
    await _ref
        .read(functionsProvider)
        .httpsCallable('resolveStopOverride')
        .call({'overrideId': overrideId, 'status': status});
  }
}

final overrideApprovalControllerProvider = Provider<OverrideApprovalController>(
  (ref) {
    return OverrideApprovalController(ref);
  },
);
