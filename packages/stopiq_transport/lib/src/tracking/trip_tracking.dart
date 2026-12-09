import '../core/firebase/firebase_apps.dart';
import '../integration/erp_session.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/firebase/firebase_providers.dart';
import '../features/driver/data/driver_repository.dart';
import 'offline_queue.dart';

const _sessionKey = 'stopiq.activeTrackingSession';
final _preferences = SharedPreferencesAsync();

abstract interface class TripTracker {
  Stream<Map<String, dynamic>> get updates;
  Future<void> start(DriverRepository repository, String tripId);
  Future<void> finish();
}

final tripTrackerProvider = Provider<TripTracker>((ref) => NativeTripTracker());

class NativeTripTracker implements TripTracker {
  final controller = StreamController<Map<String, dynamic>>.broadcast();
  TrackingWorker? worker;
  StreamSubscription<Map<String, dynamic>?>? subscription;
  @override
  Stream<Map<String, dynamic>> get updates => controller.stream;
  @override
  Future<void> start(DriverRepository repository, String tripId) async {
    final app = repository.firestore.app;
    final session = {
      'tripId': tripId,
      'uid': repository.profile.uid,
      'tenantId': repository.profile.tenantId,
      'branchId': repository.profile.branchId,
      'appName': app.name,
      'options': app.options.asMap,
      'databaseUrl': repository.realtime.databaseURL,
      'emulator': useEmulators,
      'host': emulatorHost,
      'endRequested': false,
    };
    final existing = await _preferences.getString(_sessionKey);
    if (existing != null) {
      final previous = jsonDecode(existing) as Map;
      if (previous['tripId'] != tripId || previous['uid'] != session['uid']) {
        final old = await repository.firestore
            .doc(
              'tenants/${previous['tenantId']}/branches/${previous['branchId']}/trips/${previous['tripId']}',
            )
            .get(const GetOptions(source: Source.server));
        if (old.data()?['status'] != 'completed') {
          throw StateError(
            'Finish the saved trip before starting another tracking session.',
          );
        }
        if (defaultTargetPlatform == TargetPlatform.android) {
          final service = FlutterBackgroundService();
          if (await service.isRunning()) {
            service.invoke('stopCompletedSession');
            for (var i = 0; i < 30 && await service.isRunning(); i++) {
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
            if (await service.isRunning()) {
              throw StateError(
                'Previous tracking session is stopping. Retry shortly.',
              );
            }
          }
        } else {
          await worker?.stopCapture();
          worker = null;
        }
      }
      if (previous['tripId'] == tripId && previous['uid'] == session['uid']) {
        session['endRequested'] = previous['endRequested'] == true;
      }
    }
    await _preferences.setString(_sessionKey, jsonEncode(session));
    if (defaultTargetPlatform == TargetPlatform.android) {
      final service = FlutterBackgroundService();
      subscription ??= service.on('tracking').listen((event) {
        if (event != null) controller.add(event);
      });
      if (!await service.isRunning()) {
        await service.configure(
          androidConfiguration: AndroidConfiguration(
            onStart: trackingServiceEntry,
            autoStart: false,
            autoStartOnBoot: false,
            isForegroundMode: true,
            initialNotificationTitle: 'Active bus trip',
            initialNotificationContent:
                'Sharing location with assigned families',
            foregroundServiceNotificationId: 3103,
            foregroundServiceTypes: [AndroidForegroundType.location],
          ),
          iosConfiguration: IosConfiguration(autoStart: false),
        );
        await service.startService();
      } else {
        service.invoke('resume');
      }
    } else {
      if (worker?.tripId != tripId) {
        worker = TrackingWorker(session, controller.add);
      }
      await worker!.start();
    }
  }

  @override
  Future<void> finish() async {
    final raw = await _preferences.getString(_sessionKey);
    if (raw == null) return;
    final session = Map<String, dynamic>.from(jsonDecode(raw) as Map)
      ..['endRequested'] = true;
    await _preferences.setString(_sessionKey, jsonEncode(session));
    if (defaultTargetPlatform == TargetPlatform.android) {
      final service = FlutterBackgroundService();
      if (await service.isRunning()) {
        service.invoke('finish');
      } else {
        worker = TrackingWorker(session, controller.add);
        await worker!.start();
      }
    } else {
      await worker?.requestFinish();
    }
    final until = DateTime.now().add(const Duration(seconds: 15));
    while (await _preferences.getString(_sessionKey) != null) {
      if (DateTime.now().isAfter(until)) {
        throw StateError(
          'Trip end is queued. Keep the app/service running; queued points will upload before completion.',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}

@pragma('vm:entry-point')
Future<void> trackingServiceEntry(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  WidgetsFlutterBinding.ensureInitialized();
  final raw = await _preferences.getString(_sessionKey);
  if (raw == null) {
    await service.stopSelf();
    return;
  }
  final session = Map<String, dynamic>.from(jsonDecode(raw) as Map),
      options = Map<String, dynamic>.from(session['options'] as Map);
  final app = await FirebaseApps.getOrCreate(
    name: session['appName'] as String,
    options: FirebaseOptions(
      apiKey: options['apiKey'] as String,
      appId: options['appId'] as String,
      messagingSenderId: options['messagingSenderId'] as String,
      projectId: options['projectId'] as String,
      databaseURL: options['databaseURL'] as String?,
      storageBucket: options['storageBucket'] as String?,
    ),
  );
  if (session['emulator'] != true) {
    await FirebaseAppCheck.instanceFor(app: app).activate(
      androidProvider: AndroidProvider.playIntegrity,
      appleProvider: AppleProvider.appAttest,
    );
  }
  if (session['emulator'] == true) {
    final host = session['host'] as String;
    await FirebaseAuth.instanceFor(
      app: app,
    ).useAuthEmulator(host, 9099, automaticHostMapping: false);
    FirebaseFirestore.instanceFor(
      app: app,
      databaseId: 'transport',
    ).useFirestoreEmulator(host, 8080, automaticHostMapping: false);
    FirebaseFunctions.instanceFor(
      app: app,
    ).useFunctionsEmulator(host, 5001, automaticHostMapping: false);
    FirebaseDatabase.instanceFor(
      app: app,
      databaseURL: session['databaseUrl'] as String?,
    ).useDatabaseEmulator(host, 9000, automaticHostMapping: false);
  }
  final worker = TrackingWorker(session, (event) {
    service.invoke('tracking', event);
    if (service is AndroidServiceInstance) {
      service.setForegroundNotificationInfo(
        title: 'Active bus trip',
        content:
            event['warning'] as String? ??
            'Location sharing · ${event['pending'] ?? 0} points queued',
      );
    }
    if (event['completed'] == true) service.stopSelf();
  });
  service.on('stopCompletedSession').listen((_) async {
    await worker.stopCapture();
    await service.stopSelf();
  });
  service.on('finish').listen((_) => worker.requestFinish());
  service.on('resume').listen((_) => worker.start());
  await worker.start();
}

class TrackingWorker {
  final Map<String, dynamic> session;
  final void Function(Map<String, dynamic>) _emit;
  void emit(Map<String, dynamic> event) => _emit({...event, 'tripId': tripId});
  StreamSubscription<Position>? positions;
  StreamSubscription<List<ConnectivityResult>>? connectivity;
  StreamSubscription<ServiceStatus>? gps;
  Timer? retry;
  UploadLease? uploadLease;
  SqlitePointStore? store;
  OfflinePointQueue? queue;
  Future<void> capture = Future.value();
  DateTime? sampledAt;
  int battery = 100;
  bool started = false, ending = false, checking = false;
  TrackingWorker(this.session, this._emit);
  String get tripId => session['tripId'] as String;
  FirebaseApp get app => Firebase.app(session['appName'] as String);
  Future<void> _assertNotSignedOut() async {
    if (await _preferences.getBool('stopiq.signedOut.${session['uid']}') ==
        true) {
      throw const SessionFailure(
        401,
        'Signed out: GPS remains buffered locally.',
      );
    }
  }

  Future<void> start() async {
    if (started) return;
    started = true;
    retry?.cancel();
    retry = null;
    try {
      final auth = FirebaseAuth.instanceFor(app: app);
      final user = erpAccessEnabled
          ? auth.currentUser
          : auth.currentUser ??
                await auth
                    .authStateChanges()
                    .firstWhere((u) => u != null)
                    .timeout(const Duration(seconds: 10));
      if (!erpAccessEnabled && user?.uid != session['uid']) {
        throw StateError('Sign in as the assigned driver to resume tracking.');
      }
      if (!erpAccessEnabled) {
        final trip =
            await FirebaseFirestore.instanceFor(
                  app: app,
                  databaseId: 'transport',
                )
                .doc(
                  'tenants/${session['tenantId']}/branches/${session['branchId']}/trips/$tripId',
                )
                .get();
        if (trip.data()?['status'] == 'completed') {
          await _complete();
          return;
        }
        if (trip.data()?['driverId'] != session['uid']) {
          throw StateError('Trip assignment changed.');
        }
        // A closing trip already flushed before requesting end; its RTDB grant may
        // be revoked. Recover the server's two-phase close without reopening GPS.
        if (trip.data()?['status'] == 'closing') {
          await FirebaseFunctions.instanceFor(
            app: app,
          ).httpsCallable('endTrip').call({'tripId': tripId});
          await _complete();
          return;
        }
      }
      store ??= await SqlitePointStore.open();
      final rt = FirebaseDatabase.instanceFor(
        app: app,
        databaseURL: session['databaseUrl'] as String?,
      );
      // A resumed trip may have samples from the emulator replay or a prior device.
      // Never move an existing offline queue ahead of its own unacknowledged rows.
      if (!erpAccessEnabled && (await store!.pending(tripId)).isEmpty) {
        try {
          final last = await rt
              .ref('liveTrips/${session['tenantId']}/$tripId/position')
              .get()
              .timeout(const Duration(seconds: 3));
          final value = last.value as Map?;
          await store!.ensureSequenceAbove(
            (value?['seq'] as num? ?? 0).toInt(),
          );
        } on TimeoutException {
          /* Offline same-device recovery retains the SQLite counter. */
        }
      }
      if (erpAccessEnabled) {
        uploadLease = UploadLease(() async {
          final result = await exchangeDriverSession(
            auth,
            session['tenantId'] as String,
            session['branchId'] as String,
          );
          return (result['grantExpiresAt'] as num).toInt();
        });
      }
      queue = OfflinePointQueue(store!, (point) async {
        if (erpAccessEnabled) {
          await _assertNotSignedOut();
          await uploadLease!.authorize(
            online: !(await Connectivity().checkConnectivity()).contains(
              ConnectivityResult.none,
            ),
          );
        }
        final data = {
          ...point.data,
          'seq': point.sequence,
          'pointId': point.pointId,
          'ts': ServerValue.timestamp,
        };
        await rt
            .ref('liveTrips/${session['tenantId']}/$tripId')
            .update({'position': data, 'points/${point.pointId}': data})
            .timeout(const Duration(seconds: 8));
      });
      ending = session['endRequested'] == true;
      if (!ending) await _subscribe();
      connectivity = Connectivity().onConnectivityChanged.listen(
        (_) => _tick(),
      );
      gps = Geolocator.getServiceStatusStream().listen((status) {
        if (status == ServiceStatus.disabled) {
          emit({'warning': 'GPS is off. Turn location services on.'});
        } else if (!ending) {
          _subscribe();
        }
      });
      retry = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
      await _tick();
    } catch (e) {
      await positions?.cancel();
      await connectivity?.cancel();
      await gps?.cancel();
      started = false;
      emit({'warning': 'Tracking paused: $e'});
      retry ??= Timer.periodic(const Duration(seconds: 15), (_) => start());
    }
  }

  Future<void> _subscribe() async {
    await positions?.cancel();
    final permission = await Geolocator.checkPermission();
    final settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: battery < 20
                ? LocationAccuracy.medium
                : LocationAccuracy.high,
            distanceFilter: 0,
            intervalDuration: Duration(seconds: battery < 20 ? 5 : 3),
          )
        : AppleSettings(
            accuracy: battery < 20
                ? LocationAccuracy.medium
                : LocationAccuracy.best,
            activityType: ActivityType.automotiveNavigation,
            distanceFilter: 0,
            pauseLocationUpdatesAutomatically: false,
            showBackgroundLocationIndicator: true,
            allowBackgroundLocationUpdates:
                permission == LocationPermission.always,
          );
    positions = Geolocator.getPositionStream(locationSettings: settings).listen(
      (position) async {
        if (ending ||
            position.accuracy > 100 ||
            (!erpAccessEnabled &&
                FirebaseAuth.instanceFor(app: app).currentUser?.uid !=
                    session['uid'])) {
          return;
        }
        final now = position.timestamp;
        final speed = position.speed.clamp(0.0, 100.0);
        if (sampledAt != null &&
            now.difference(sampledAt!) <
                sampleInterval(speed: speed, battery: battery)) {
          return;
        }
        sampledAt = now;
        capture = capture
            .then(
              (_) => queue!.add(tripId, {
                'tenantId': session['tenantId'],
                'branchId': session['branchId'],
                'tripId': tripId,
                'lat': position.latitude,
                'lng': position.longitude,
                'speed': speed,
                'heading': position.heading < 0 ? 0 : position.heading % 360,
                'capturedAt': now.millisecondsSinceEpoch,
                'accuracy': position.accuracy,
                'status': speed < 1.5 ? 'stopped' : 'en_route',
              }),
            )
            .catchError((Object e) {
              emit({'warning': 'Could not persist GPS sample: $e'});
            });
        await capture;
        emit({
          'lat': position.latitude,
          'lng': position.longitude,
          'heading': position.heading,
          'speed': speed,
        });
        await _tick();
      },
      onError: (Object error) {
        positions?.cancel();
        positions = null;
        emit({'warning': 'Location permission or GPS unavailable: $error'});
      },
    );
  }

  Future<void> _tick() async {
    if (checking || queue == null) return;
    checking = true;
    try {
      final raw = await _preferences.getString(_sessionKey);
      if (raw != null && (jsonDecode(raw) as Map)['endRequested'] == true) {
        ending = true;
        await positions?.cancel();
      }
      final level = await Battery().batteryLevel;
      final changed = (battery < 20) != (level < 20);
      battery = level;
      if (changed && !ending) await _subscribe();
      if (!erpAccessEnabled &&
          FirebaseAuth.instanceFor(app: app).currentUser?.uid !=
              session['uid']) {
        await positions?.cancel();
        positions = null;
        emit({'warning': 'Sign in as the assigned driver to resume tracking.'});
        return;
      }
      final permission = await Geolocator.checkPermission();
      if (!ending &&
          positions == null &&
          (permission == LocationPermission.always ||
              permission == LocationPermission.whileInUse) &&
          await Geolocator.isLocationServiceEnabled()) {
        await _subscribe();
      }
      final warning =
          permission == LocationPermission.denied ||
              permission == LocationPermission.deniedForever
          ? 'Location permission revoked'
          : !await Geolocator.isLocationServiceEnabled()
          ? 'GPS is off'
          : battery < 20
          ? 'Low battery ($battery%) — reduced sampling'
          : permission != LocationPermission.always
          ? 'Background location unavailable; keep the app open'
          : null;
      final networks = await Connectivity().checkConnectivity();
      if (networks.contains(ConnectivityResult.none)) {
        emit({
          'warning': 'No network. GPS points are buffered on this device.',
          'pending': (await store!.pending(tripId)).length,
        });
        return;
      }
      if (erpAccessEnabled) {
        await _assertNotSignedOut();
        await uploadLease!.authorize(online: true);
        final trip =
            await FirebaseFirestore.instanceFor(
                  app: app,
                  databaseId: 'transport',
                )
                .doc(
                  'tenants/${session['tenantId']}/branches/${session['branchId']}/trips/$tripId',
                )
                .get(const GetOptions(source: Source.server));
        if (trip.data()?['status'] == 'completed') {
          await _complete();
          return;
        }
        if (trip.data()?['driverId'] != session['uid'] ||
            !['in_progress', 'closing'].contains(trip.data()?['status'])) {
          throw StateError(
            'Trip no longer assigned or active. Buffered points are retained.',
          );
        }
      }
      await queue!.flush(tripId);
      emit({
        'pending': (await store!.pending(tripId)).length,
        'warning': warning,
      });
      if (ending) {
        await capture;
        await queue!.flush(tripId);
        await FirebaseFunctions.instanceFor(
          app: app,
        ).httpsCallable('endTrip').call({'tripId': tripId});
        await _complete();
      }
    } catch (error) {
      emit({
        'warning':
            'No network or upload unavailable. Buffered points retained: $error',
        'pending': (await store!.pending(tripId)).length,
      });
    } finally {
      checking = false;
    }
  }

  Future<void> requestFinish() async {
    ending = true;
    session['endRequested'] = true;
    await _preferences.setString(_sessionKey, jsonEncode(session));
    await positions?.cancel();
    await capture;
    await _tick();
  }

  Future<void> stopCapture() async {
    ending = true;
    await positions?.cancel();
    await connectivity?.cancel();
    await gps?.cancel();
    retry?.cancel();
    await capture;
  }

  Future<void> _complete() async {
    await stopCapture();
    final raw = await _preferences.getString(_sessionKey);
    if (raw != null && (jsonDecode(raw) as Map)['tripId'] == tripId) {
      await _preferences.remove(_sessionKey);
    }
    emit({'completed': true});
  }
}
