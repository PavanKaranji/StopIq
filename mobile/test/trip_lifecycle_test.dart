import 'package:stopiq_transport/src/tracking/trip_tracking.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/core/models/user_profile.dart';
import 'package:stopiq_transport/src/features/admin/domain/bus_model.dart';
import 'package:stopiq_transport/src/features/driver/data/driver_repository.dart';
import 'package:stopiq_transport/src/features/driver/presentation/driver_providers.dart';

class TestRepository extends Fake implements DriverRepository {
  @override
  String? currentTripId;
  int starts = 0, ends = 0, writes = 0;
  bool failStart = false, failEnd = false;
  @override
  Future<String> startTrip({
    required String routeId,
    required String driverId,
    required String type,
  }) async {
    starts++;
    if (failStart) throw StateError('Server rejected');
    return currentTripId = 'unique-trip-$starts';
  }

  @override
  Future<void> endTrip(String tripId) async {
    ends++;
    if (failEnd) throw StateError('Offline');
    currentTripId = null;
  }

  @override
  Future<void> updateBusLocation({
    required double lat,
    required double lng,
    required String status,
    required int estimatedDelayMinutes,
  }) async {
    writes++;
  }
}

class TestSource extends TrackingSource {
  final controller = StreamController<Position>.broadcast();
  bool denied = false;
  int preparations = 0;
  @override
  Future<void> prepare() async {
    preparations++;
    if (denied) throw StateError('Permission denied');
  }

  @override
  Stream<Position> positions() => controller.stream;
}

class FakeStore extends Fake implements FirebaseFirestore {}

class FakeFunctions extends Fake implements FirebaseFunctions {}

class FakeRealtime extends Fake implements FirebaseDatabase {}

class CommandRepository extends DriverRepository {
  final commands = <Map<String, dynamic>>[];
  CommandRepository()
    : super(
        FakeStore(),
        profileFromClaims('driver1', {
          'role': 'driver',
          'tenantId': 't',
          'branchId': 'b',
        }),
        'bus1',
        FakeFunctions(),
        FakeRealtime(),
      );
  @override
  String newCommandId() => 'stable-command';
  @override
  Future<Map<String, dynamic>> command(
    String name,
    Map<String, dynamic> data,
  ) async {
    commands.add(data);
    return {};
  }
}

class TestTripTracker implements TripTracker {
  final events = StreamController<Map<String, dynamic>>.broadcast();
  final flushed = Completer<void>();
  int starts = 0;
  @override
  Stream<Map<String, dynamic>> get updates => events.stream;
  @override
  Future<void> start(DriverRepository repository, String tripId) async {
    starts++;
  }

  @override
  Future<void> finish() => flushed.future;
}

void main() {
  test(
    'native trip end waits for queue flush and completed events ignore other trips',
    () async {
      final repo = TestRepository(),
          source = TestSource(),
          tracker = TestTripTracker();
      final notifier = TripNotifier(
        repo,
        source,
        DriverConfig.defaultConfig,
        tracker: tracker,
      );
      await notifier.startTrip();
      expect(tracker.starts, 1);
      tracker.events.add({'completed': true, 'tripId': 'another-trip'});
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.isTripActive, true);
      final ending = notifier.endTrip();
      await Future<void>.delayed(Duration.zero);
      expect(repo.ends, 0);
      tracker.flushed.complete();
      await ending;
      expect(repo.ends, 1);
      expect(notifier.state.isTripActive, false);
      notifier.dispose();
      await source.controller.close();
      await tracker.events.close();
    },
  );
  test(
    'bulk attendance splits large rosters into bounded independent commands',
    () async {
      final repo = CommandRepository();
      await repo.markStopBoardingBulk(
        tripId: 'trip1',
        stopId: 'stop1',
        students: List.generate(
          251,
          (i) => {'studentId': 's$i', 'studentName': 'Student $i'},
        ),
        driverId: 'driver1',
      );
      expect(repo.commands.map((c) => (c['studentIds'] as List).length), [
        100,
        100,
        51,
      ]);
      expect(repo.commands.map((c) => c['commandId']).toSet().length, 3);
      expect(
        repo.commands.every(
          (c) => c['bulk'] == true && c['status'] == 'boarded',
        ),
        isTrue,
      );
    },
  );
  test(
    'claims reject missing/legacy authority and do not infer phone suffix roles',
    () {
      expect(
        () => profileFromClaims('uid', {
          'role': 'transportAdmin',
          'schoolId': 'schoolA',
        }, phone: '+910000000011'),
        throwsStateError,
      );
      expect(
        () => profileFromClaims('uid', {
          'role': 'driver',
          'tenantId': '../tenant',
          'branchId': 'b',
        }),
        throwsStateError,
      );
      final p = profileFromClaims('uid', {
        'role': 'parent',
        'tenantId': 't',
        'branchId': 'b',
      }, phone: '+910000000011');
      expect(p.role, 'parent');
      expect(p.scopePath, 'tenants/t/branches/b');
    },
  );
  test('trip reset clears old coordinates and timestamps', () {
    final old = TripState(
      lastWrittenLat: 13,
      lastWrittenLng: 77,
      lastWrittenTime: DateTime.now(),
      lastHeartbeatTime: DateTime.now(),
    );
    final reset = old.copyWith(resetPosition: true);
    expect(reset.lastWrittenLat, isNull);
    expect(reset.lastWrittenLng, isNull);
    expect(reset.lastWrittenTime, isNull);
    expect(reset.lastHeartbeatTime, isNull);
  });
  test(
    'permission denial never creates an active trip or starts simulation',
    () async {
      final repository = TestRepository(), source = TestSource()..denied = true;
      final notifier = TripNotifier(
        repository,
        source,
        DriverConfig.defaultConfig,
      );
      await expectLater(notifier.startTrip(), throwsStateError);
      expect(repository.starts, 0);
      expect(notifier.state.isTripActive, false);
      expect(notifier.state.isSimulating, false);
      expect(notifier.state.error, contains('Permission denied'));
      notifier.dispose();
      await source.controller.close();
    },
  );
  test(
    'server start failure rolls back local activity and permits retry',
    () async {
      final repository = TestRepository()..failStart = true,
          source = TestSource();
      final notifier = TripNotifier(
        repository,
        source,
        DriverConfig.defaultConfig,
      );
      await expectLater(notifier.startTrip(), throwsStateError);
      expect(notifier.state.isTripActive, false);
      expect(notifier.state.busy, false);
      repository.failStart = false;
      await notifier.startTrip();
      expect(notifier.state.isTripActive, true);
      notifier.dispose();
      await source.controller.close();
    },
  );
  test(
    'end failure preserves trip identity for retry, successful end clears it',
    () async {
      final repository = TestRepository(), source = TestSource();
      final notifier = TripNotifier(
        repository,
        source,
        DriverConfig.defaultConfig,
      );
      await notifier.startTrip();
      final trip = notifier.state.tripId;
      repository.failEnd = true;
      await expectLater(notifier.endTrip(), throwsStateError);
      expect(notifier.state.tripId, trip);
      expect(notifier.state.status, 'paused');
      repository.failEnd = false;
      await notifier.endTrip();
      expect(notifier.state.tripId, isNull);
      expect(notifier.state.isTripActive, false);
      await notifier.restore(trip!, 'pickup');
      expect(notifier.state.isTripActive, false);
      notifier.dispose();
      await source.controller.close();
    },
  );
  test(
    'restore resumes the existing trip without creating a new one',
    () async {
      final repository = TestRepository(), source = TestSource();
      final notifier = TripNotifier(
        repository,
        source,
        DriverConfig.defaultConfig,
      );
      await notifier.restore('persisted', 'pickup');
      expect(repository.starts, 0);
      expect(repository.currentTripId, 'persisted');
      expect(notifier.state.isTripActive, true);
      expect(source.preparations, 1);
      await notifier.restore('persisted', 'pickup');
      expect(source.preparations, 1);
      source.controller.addError(StateError('GPS disabled'));
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.status, 'paused');
      expect(notifier.state.error, contains('GPS disabled'));
      notifier.dispose();
      await source.controller.close();
    },
  );
  test('simulation is unavailable outside emulator mode', () {
    final notifier = TripNotifier(
      TestRepository(),
      TestSource(),
      DriverConfig.defaultConfig,
    );
    notifier.toggleSimulation(true);
    expect(notifier.state.isSimulating, false);
    notifier.dispose();
  });
  testWidgets('simulation completion uses the durable trip end command', (
    tester,
  ) async {
    final repository = TestRepository(), source = TestSource();
    final notifier = TripNotifier(
      repository,
      source,
      DriverConfig.defaultConfig,
      allowSimulation: true,
    );
    notifier.toggleSimulation(true);
    await notifier.startTrip();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 10));
    }
    expect(repository.ends, 1);
    expect(notifier.state.isTripActive, false);
    expect(notifier.state.tripId, isNull);
    notifier.dispose();
    await source.controller.close();
  });
  test('bus status snapshots do not recreate the tracking notifier', () async {
    final buses = StreamController<BusModel?>.broadcast();
    final p = UserProfile(
      uid: 'd',
      name: 'Driver',
      role: 'driver',
      schoolId: 'b',
      tenantId: 't',
      branchId: 'b',
      createdAt: DateTime(1970),
      updatedAt: DateTime(1970),
    );
    final container = ProviderContainer(
      overrides: [
        userProfileProvider.overrideWith((ref) => Stream.value(p)),
        driverAssignedBusProvider.overrideWith((ref) => buses.stream),
        firestoreProvider.overrideWithValue(FakeStore()),
        functionsProvider.overrideWithValue(FakeFunctions()),
        realtimeProvider.overrideWithValue(FakeRealtime()),
      ],
    );
    await container.read(userProfileProvider.future);
    final ready = container.read(driverAssignedBusProvider.future);
    buses.add(const BusModel(busId: 'bus', schoolId: 'b', plateNumber: 'TEST'));
    await ready;
    final before = container.read(tripNotifierProvider.notifier);
    buses.add(
      const BusModel(
        busId: 'bus',
        schoolId: 'b',
        plateNumber: 'TEST',
        status: 'en_route',
        currentLat: 13,
        currentLng: 77,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      identical(before, container.read(tripNotifierProvider.notifier)),
      true,
    );
    container.dispose();
    await buses.close();
  });
  test(
    'retained driver notifier becomes inert on logout without constructing an unauthorized repository',
    () async {
      final profiles = StreamController<UserProfile?>.broadcast();
      final p = UserProfile(
        uid: 'd',
        name: 'Driver',
        role: 'driver',
        schoolId: 'b',
        tenantId: 't',
        branchId: 'b',
        createdAt: DateTime(1970),
        updatedAt: DateTime(1970),
      );
      final container = ProviderContainer(
        overrides: [
          userProfileProvider.overrideWith((ref) => profiles.stream),
          driverRepositoryProvider.overrideWith((ref) {
            if (ref.watch(userProfileProvider).valueOrNull == null) {
              throw StateError('Unauthorized repository constructed');
            }
            return TestRepository();
          }),
        ],
      );
      final ready = container.read(userProfileProvider.future);
      profiles.add(p);
      await ready;
      final errors = <Object>[];
      final subscription = container.listen(
        tripNotifierProvider,
        (_, next) {},
        onError: (e, st) => errors.add(e),
        fireImmediately: true,
      );
      profiles.add(null);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(errors, isEmpty);
      expect(container.read(tripNotifierProvider).isTripActive, isFalse);
      await expectLater(
        container.read(tripNotifierProvider.notifier).startTrip(),
        throwsStateError,
      );
      subscription.close();
      container.dispose();
      await profiles.close();
    },
  );
}
