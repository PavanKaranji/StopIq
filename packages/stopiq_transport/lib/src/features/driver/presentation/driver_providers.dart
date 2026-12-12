import '../../../tracking/trip_tracking.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/features/driver/data/driver_repository.dart';
import 'package:stopiq_transport/src/features/driver/domain/route_submission_model.dart';

import 'package:stopiq_transport/src/features/admin/domain/bus_model.dart';

/// Streams the bus document assigned to the active driver.
final driverAssignedBusProvider = StreamProvider.autoDispose<BusModel?>((ref) {
  final profile = ref.watch(userProfileProvider).asData?.value;
  if (profile?.role != 'driver') return Stream.value(null);
  final firestore = ref.watch(firestoreProvider);
  final schoolId = profile!.scopePath;
  return firestore
      .doc(schoolId)
      .collection('buses')
      .where('driverId', isEqualTo: profile.uid)
      .limit(1)
      .snapshots()
      .scoped(ref.watch(scopedListenersProvider))
      .map(
        (snap) => snap.docs.isEmpty
            ? null
            : BusModel.fromJson(snap.docs.first.data()),
      );
});

/// Provider for [DriverRepository].
/// Uses only token scope and selected bus identity; telemetry updates do not recreate it.
final driverRepositoryProvider = Provider<DriverRepository>((ref) {
  final profile = ref.watch(userProfileProvider).value;
  final busId = ref.watch(
    driverAssignedBusProvider.select((value) => value.valueOrNull?.busId),
  );
  if (profile == null) throw StateError('Sign in first');
  return DriverRepository(
    ref.watch(firestoreProvider),
    profile,
    busId ?? '',
    ref.watch(functionsProvider),
    ref.watch(realtimeProvider),
  );
});

/// Streams configuration settings.
final driverConfigProvider = StreamProvider<DriverConfig>((ref) {
  if (ref.watch(userProfileProvider).asData?.value?.role != 'driver') {
    return Stream.value(DriverConfig.defaultConfig());
  }
  final repository = ref.watch(driverRepositoryProvider);
  return repository.watchConfig().scoped(ref.watch(scopedListenersProvider));
});

@immutable
class TripState {
  final bool isTripActive;
  final String? tripId;
  final double? lastWrittenLat, lastWrittenLng;
  final DateTime? lastWrittenTime, lastHeartbeatTime;
  final String status;
  final double heading;
  final int estimatedDelayMinutes;
  final bool isSimulating, busy;
  final int simulationStep;
  final String? error;
  const TripState({
    this.isTripActive = false,
    this.tripId,
    this.lastWrittenLat,
    this.lastWrittenLng,
    this.lastWrittenTime,
    this.lastHeartbeatTime,
    this.status = 'offline',
    this.heading = 0,
    this.estimatedDelayMinutes = 0,
    this.isSimulating = false,
    this.simulationStep = 0,
    this.busy = false,
    this.error,
  });
  TripState copyWith({
    bool? isTripActive,
    String? tripId,
    double? lastWrittenLat,
    double? lastWrittenLng,
    DateTime? lastWrittenTime,
    DateTime? lastHeartbeatTime,
    String? status,
    double? heading,
    int? estimatedDelayMinutes,
    bool? isSimulating,
    int? simulationStep,
    bool? busy,
    String? error,
    bool resetPosition = false,
  }) => TripState(
    isTripActive: isTripActive ?? this.isTripActive,
    tripId: tripId ?? this.tripId,
    lastWrittenLat: resetPosition
        ? null
        : lastWrittenLat ?? this.lastWrittenLat,
    lastWrittenLng: resetPosition
        ? null
        : lastWrittenLng ?? this.lastWrittenLng,
    lastWrittenTime: resetPosition
        ? null
        : lastWrittenTime ?? this.lastWrittenTime,
    lastHeartbeatTime: resetPosition
        ? null
        : lastHeartbeatTime ?? this.lastHeartbeatTime,
    status: status ?? this.status,
    heading: heading ?? this.heading,
    estimatedDelayMinutes: estimatedDelayMinutes ?? this.estimatedDelayMinutes,
    isSimulating: isSimulating ?? this.isSimulating,
    simulationStep: simulationStep ?? this.simulationStep,
    busy: busy ?? this.busy,
    error: error,
  );
}

/// Injectable location boundary permits permission, failure and recovery tests.
class TrackingSource {
  Future<void> prepare() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('Turn on location services.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      throw StateError(
        'Location permission is required. Enable it in Settings.',
      );
    }
  }

  Stream<Position> positions() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    ),
  );
}

final trackingSourceProvider = Provider<TrackingSource>(
  (ref) => TrackingSource(),
);

class TripNotifier extends StateNotifier<TripState> {
  final DriverRepository? _repository;
  DriverRepository get repository =>
      _repository ?? (throw StateError('Sign in first'));
  final TrackingSource source;
  final DriverConfig Function() config;
  final bool allowSimulation;
  final TripTracker? tracker;
  StreamSubscription<Map<String, dynamic>>? _tracking;
  StreamSubscription<Position>? _subscription;
  Timer? _simulation;
  Timer? _checks;
  DateTime? _lastMovement;
  bool _writing = false;
  final Set<String> _completedTrips = {};
  TripNotifier(
    this._repository,
    this.source,
    this.config, {
    this.allowSimulation = false,
    this.tracker,
  }) : super(const TripState());
  void toggleSimulation(bool value) {
    if (!state.isTripActive && !state.busy && (!value || allowSimulation)) {
      state = state.copyWith(isSimulating: value);
    }
  }

  void _cleanup() {
    _tracking?.cancel();
    _tracking = null;
    _subscription?.cancel();
    _subscription = null;
    _simulation?.cancel();
    _simulation = null;
    _checks?.cancel();
    _checks = null;
  }

  @override
  void dispose() {
    _cleanup();
    super.dispose();
  }

  Future<void> startTrip({
    String type = 'pickup',
    String routeId = '',
    String driverId = '',
  }) async {
    if (_repository == null) throw StateError('Sign in first');
    if (state.busy) return;
    state = state.copyWith(busy: true);
    try {
      if (!state.isSimulating) await source.prepare();
      final tripId = await repository.startTrip(
        routeId: routeId,
        driverId: driverId,
        type: type,
      );
      if (!mounted) return;
      repository.currentTripId = tripId;
      state = TripState(
        isTripActive: true,
        tripId: tripId,
        status: 'en_route',
        isSimulating: state.isSimulating,
      );
      await _track();
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          busy: false,
          error: e.toString(),
          status: state.isTripActive ? 'paused' : 'offline',
        );
      }
      rethrow;
    }
  }

  Future<void> restore(
    String tripId,
    String type, {
    String status = 'in_progress',
  }) async {
    if (state.tripId == tripId ||
        state.busy ||
        _completedTrips.contains(tripId)) {
      return;
    }
    repository.currentTripId = tripId;
    state = TripState(
      isTripActive: true,
      tripId: tripId,
      status: 'paused',
      busy: status != 'closing',
      isSimulating: state.isSimulating,
    );
    if (status == 'closing') return;
    try {
      if (!state.isSimulating && tracker == null) await source.prepare();
      if (status == 'starting') {
        await repository.startTrip(routeId: '', driverId: '', type: type);
      }
      if (!mounted) return;
      state = state.copyWith(busy: false, status: 'en_route');
      await _track();
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          busy: false,
          status: 'paused',
          error: e.toString(),
        );
      }
    }
  }

  Future<void> endTrip() async {
    if (state.busy || state.tripId == null) return;
    final tripId = state.tripId!;
    state = state.copyWith(busy: true);
    if (tracker == null || state.isSimulating) _cleanup();
    try {
      if (!state.isSimulating && tracker != null) await tracker!.finish();
      await repository.endTrip(tripId);
      _completedTrips.add(tripId);
      if (mounted) state = TripState(isSimulating: state.isSimulating);
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          busy: false,
          status: 'paused',
          error: e.toString(),
        );
      }
      rethrow;
    }
  }

  Future<void> _track() async {
    _cleanup();
    if (!state.isSimulating && tracker != null) {
      _tracking = tracker!.updates.listen((event) {
        if (!mounted ||
            (event['tripId'] != null && event['tripId'] != state.tripId)) {
          return;
        }
        if (event['completed'] == true) {
          if (state.tripId != null) _completedTrips.add(state.tripId!);
          state = const TripState();
          return;
        }
        state = state.copyWith(
          heading: (event['heading'] as num?)?.toDouble(),
          lastWrittenLat: (event['lat'] as num?)?.toDouble(),
          lastWrittenLng: (event['lng'] as num?)?.toDouble(),
          error: event['warning'] as String?,
          status: event['warning'] == null ? 'en_route' : 'paused',
        );
      });
      await tracker!.start(repository, state.tripId!);
      return;
    }
    _lastMovement = DateTime.now();
    _checks = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _periodicCheck(),
    );
    if (state.isSimulating) {
      // Legacy injectable source for lifecycle tests. Demo replay uses scripts/replay-gps.cjs.
      _simulation = Timer.periodic(const Duration(seconds: 10), (_) {
        if (state.simulationStep >= 7) {
          endTrip().catchError((Object _) {});
          return;
        }
        final step = state.simulationStep;
        _position(28.6139 + step * 0.0007, 77.2090 + step * 0.0015);
        state = state.copyWith(simulationStep: step + 1);
      });
    } else {
      _subscription = source.positions().listen(
        (p) => _position(p.latitude, p.longitude),
        onError: (Object e) {
          _cleanup();
          if (mounted) {
            state = state.copyWith(status: 'paused', error: e.toString());
          }
        },
      );
    }
  }

  Future<void> _position(double lat, double lng) async {
    if (!mounted || !state.isTripActive || state.busy || _writing) return;
    final tripId = state.tripId;
    final now = DateTime.now();
    final settings = config();
    if (state.lastWrittenLat == null ||
        Geolocator.distanceBetween(
              state.lastWrittenLat!,
              state.lastWrittenLng!,
              lat,
              lng,
            ) >=
            settings.movementThresholdMeters) {
      _lastMovement = now;
    }
    if (state.lastWrittenLat != null &&
        Geolocator.distanceBetween(
              state.lastWrittenLat!,
              state.lastWrittenLng!,
              lat,
              lng,
            ) <
            settings.movementThresholdMeters &&
        now.difference(state.lastWrittenTime!).inSeconds <
            settings.heartbeatIntervalSeconds) {
      return;
    }
    _writing = true;
    try {
      await repository.updateBusLocation(
        lat: lat,
        lng: lng,
        status: 'en_route',
        estimatedDelayMinutes: 0,
      );
      if (mounted && state.tripId == tripId && !state.busy) {
        state = state.copyWith(
          lastWrittenLat: lat,
          lastWrittenLng: lng,
          lastWrittenTime: now,
          status: 'en_route',
        );
      }
    } catch (e) {
      if (mounted) state = state.copyWith(error: e.toString());
    } finally {
      _writing = false;
    }
  }

  Future<void> _periodicCheck() async {
    if (!mounted ||
        !state.isTripActive ||
        state.busy ||
        _writing ||
        state.lastWrittenLat == null) {
      return;
    }
    final now = DateTime.now(), settings = config();
    final elapsed = now.difference(_lastMovement ?? now).inMinutes;
    final delay = elapsed >= settings.trafficDetectionMinutes ? elapsed : 0;
    final status = delay >= 5
        ? 'stopped'
        : delay > 0
        ? 'traffic'
        : 'en_route';
    if (now.difference(state.lastWrittenTime!).inSeconds <
            settings.heartbeatIntervalSeconds &&
        delay == state.estimatedDelayMinutes) {
      return;
    }
    _writing = true;
    try {
      await repository.updateBusLocation(
        lat: state.lastWrittenLat!,
        lng: state.lastWrittenLng!,
        status: status,
        estimatedDelayMinutes: delay,
      );
      if (mounted && !state.busy) {
        state = state.copyWith(
          status: status,
          estimatedDelayMinutes: delay,
          lastWrittenTime: now,
          lastHeartbeatTime: now,
        );
      }
    } catch (e) {
      if (mounted) state = state.copyWith(error: e.toString());
    } finally {
      _writing = false;
    }
  }
}

final tripNotifierProvider = StateNotifierProvider<TripNotifier, TripState>((
  ref,
) {
  // Riverpod may rebuild a retained notifier before go_router removes the old
  // driver page. An unauthenticated state must construct no scoped repository.
  if (ref.watch(userProfileProvider).valueOrNull?.role != 'driver') {
    return TripNotifier(null, TrackingSource(), DriverConfig.defaultConfig);
  }
  return TripNotifier(
    ref.watch(driverRepositoryProvider),
    ref.watch(trackingSourceProvider),
    () => ref.read(driverConfigProvider).value ?? DriverConfig.defaultConfig(),
    tracker: ref.watch(tripTrackerProvider),
    allowSimulation: false,
  );
});

/// Streams all submissions recorded by the current driver.
final driverSubmissionsStreamProvider =
    StreamProvider.autoDispose<List<RouteSubmission>>((ref) {
      final profile = ref.watch(userProfileProvider).asData?.value;
      if (profile?.role != 'driver') return Stream.value([]);
      final repo = ref.watch(driverRepositoryProvider);
      return repo
          .watchDriverSubmissions(profile!.uid)
          .scoped(ref.watch(scopedListenersProvider));
    });

final driverStopProgressProvider =
    StreamProvider.autoDispose<Map<String, dynamic>>((ref) {
      final tripId = ref.watch(tripNotifierProvider.select((s) => s.tripId));
      if (tripId == null ||
          ref.watch(userProfileProvider).asData?.value?.role != 'driver') {
        return Stream.value({});
      }
      return ref
          .watch(driverRepositoryProvider)
          .branch
          .collection('trips')
          .doc(tripId)
          .snapshots()
          .scoped(ref.watch(scopedListenersProvider))
          .map(
            (s) => Map<String, dynamic>.from(
              s.data()?['stopStates'] as Map? ?? {},
            ),
          );
    });
