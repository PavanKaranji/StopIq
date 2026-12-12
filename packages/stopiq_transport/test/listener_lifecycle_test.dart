import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/features/auth/data/auth_repository.dart';
import 'package:stopiq_transport/src/features/parent/presentation/parent_providers.dart';
import 'package:stopiq_transport/src/features/driver/presentation/driver_providers.dart';
import 'package:stopiq_transport/src/features/driver/presentation/attendance_providers.dart';
import 'package:stopiq_transport/src/features/admin/presentation/admin_providers.dart';
import 'package:stopiq_transport/src/features/admin/domain/bus_model.dart';
import 'package:stopiq_transport/src/live/live_trip_repository.dart';
import 'package:stopiq_transport/src/integration/tenant_context.dart';
import 'demo_login_test.dart' show TestAuth, ProofUser;
import 'integration_test.dart' show flush;

class PositionSource extends Fake implements LiveTripRepository {
  int opened = 0, closed = 0;
  @override
  Stream<LiveTripPosition?> watchPosition(String tenant, String trip) {
    expect(trip, 'trip');
    final stream = StreamController<LiveTripPosition?>(
      onListen: () => opened++,
      onCancel: () => closed++,
    );
    return stream.stream;
  }

  @override
  Stream<Map<String, dynamic>> watchEtas(String tenant, String trip) {
    final stream = StreamController<Map<String, dynamic>>(
      onListen: () => opened++,
      onCancel: () => closed++,
    );
    return stream.stream;
  }
}

void main() {
  test(
    'logout waits for native listener cancellation before revoking access',
    () async {
      final owner = ScopedListeners(), barrier = Completer<void>();
      final order = <String>[];
      final source = StreamController<int>(
        onCancel: () async {
          order.add('cancel-start');
          await barrier.future;
          order.add('cancel-done');
        },
      );
      final sub = source.stream.scoped(owner).listen((_) {});
      final auth = TestAuth()..user = ProofUser({});
      final repository = AuthRepository(
        auth,
        beforeLogout: () async {
          await owner.pause();
          order.add('revoke');
        },
      );
      final logout = repository.signOut();
      var secondPauseDone = false;
      final second = owner.pause().then((_) => secondPauseDone = true);
      await flush();
      expect(order, ['cancel-start']);
      expect(auth.currentUser, isNotNull);
      expect(secondPauseDone, isFalse);
      barrier.complete();
      await logout;
      await second;
      expect(order, ['cancel-start', 'cancel-done', 'revoke']);
      expect(auth.currentUser, isNull);
      var opened = false;
      await owner.watch(() {
        opened = true;
        return Stream.value(1);
      }).toList();
      expect(opened, isFalse);
      owner.resume();
      expect(await owner.watch(() => Stream.value(2)).toList(), [2]);
      await sub.cancel();
      owner.dispose();
      await source.close();
    },
  );
  test(
    'listener errors remain visible and are not retried or swallowed',
    () async {
      final owner = ScopedListeners();
      await expectLater(
        owner.watch(() => Stream<int>.error(StateError('permission-denied'))),
        emitsError(isStateError),
      );
      owner.dispose();
    },
  );
  test(
    'discarding a loaded parent family cancels its native source',
    () async {
      var cancelled = 0;
      final source = StreamController<BusModel?>(onCancel: () => cancelled++);
      final container = ProviderContainer(
        overrides: [
          parentBusMetadataProvider.overrideWith((ref, id) => source.stream),
        ],
      );
      final sub = container.listen(parentBusMetadataProvider('bus'), (_, _) {});
      await flush();
      expect(source.hasListener, isTrue);
      source.add(null);
      await flush();
      sub.close();
      await container.pump();
      await flush();
      expect(cancelled, 1);
      container.dispose();
      await source.close();
    },
  );
  test(
    'wrong-role and signed-out providers never open Firestore readers',
    () async {
      for (final role in [null, 'parent', 'driver', 'transport_admin']) {
        final context = role == null
            ? null
            : TenantContext.fromClaims('uid', {
                'tenantId': 'tenant',
                'branchId': 'branch',
                'role': role,
              });
        final profile = role == null
            ? null
            : profileFromClaims('uid', {
                'tenantId': 'tenant',
                'branchId': 'branch',
                'role': role,
              });
        final container = ProviderContainer(
          overrides: [
            tenantContextProvider.overrideWith((ref) => Stream.value(context)),
            userProfileProvider.overrideWith((ref) => Stream.value(profile)),
            firestoreProvider.overrideWith(
              (ref) => throw StateError('Forbidden reader opened'),
            ),
          ],
        );
        await container.read(userProfileProvider.future);
        if (role != 'parent') {
          expect(
            await container.read(parentBusMetadataProvider('old-bus').future),
            isNull,
          );
          expect(await container.read(parentChildrenProvider.future), isEmpty);
        }
        if (role != 'driver') {
          expect(
            await container.read(driverAssignedBusProvider.future),
            isNull,
          );
          expect(await container.read(driverStudentsProvider.future), isEmpty);
          expect(await container.read(driverRouteProvider.future), isNull);
        }
        if (role != 'transport_admin') {
          expect(
            await container.read(adminBusesStreamProvider.future),
            isEmpty,
          );
        }
        container.dispose();
      }
    },
  );
  test(
    'parent telemetry waits for readable in-progress trip and cancels on closing',
    () async {
      final source = PositionSource();
      final trip = StreamController<Map<String, dynamic>?>.broadcast();
      final profile = profileFromClaims('parent', {
        'tenantId': 'tenant',
        'branchId': 'branch',
        'role': 'parent',
      });
      final container = ProviderContainer(
        overrides: [
          userProfileProvider.overrideWith((ref) => Stream.value(profile)),
          parentBusMetadataProvider.overrideWith(
            (ref, id) => Stream.value(
              const BusModel(
                busId: 'bus',
                schoolId: 'branch',
                plateNumber: 'synthetic',
                activeTripId: 'trip',
              ),
            ),
          ),
          parentReadableTripProvider.overrideWith((ref, id) => trip.stream),
          liveTripRepositoryProvider.overrideWithValue(source),
        ],
      );
      final position = container.listen(
        activeBusLocationStreamProvider('bus'),
        (_, _) {},
      );
      final eta = container.listen(parentEtasStreamProvider('bus'), (_, _) {});
      await flush();
      for (final value in [
        null,
        {'tripId': 'trip', 'status': 'starting'},
      ]) {
        trip.add(value);
        await flush();
        expect(source.opened, 0);
      }
      trip.add({'tripId': 'trip', 'status': 'in_progress'});
      await flush();
      expect(source.opened, 2);
      trip.add({'tripId': 'trip', 'status': 'closing'});
      await flush();
      expect(source.closed, 2);
      expect(
        await container.read(parentEtasStreamProvider('bus').future),
        isEmpty,
      );
      position.close();
      eta.close();
      container.dispose();
      await trip.close();
    },
  );
}
