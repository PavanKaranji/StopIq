import 'firebase_apps.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';

/// Initialized, emulator-configured clients. Publish these only after [initialize]
/// completes. FlutterFire's platform delegates require the default app to exist.
class TransportFirebase {
  final FirebaseApp app;
  final FirebaseAuth auth;
  final FirebaseFirestore firestore;
  final FirebaseFunctions functions;
  final FirebaseDatabase realtime;
  final FirebaseStorage storage;

  TransportFirebase._(this.app, String? databaseUrl, bool emulator)
    : auth = FirebaseAuth.instanceFor(app: app),
      firestore = FirebaseFirestore.instanceFor(
        app: app,
        databaseId: 'transport',
      ),
      functions = FirebaseFunctions.instanceFor(app: app),
      realtime = FirebaseDatabase.instanceFor(
        app: app,
        databaseURL: databaseUrl,
      ),
      storage = FirebaseStorage.instanceFor(
        app: app,
        bucket: emulator ? 'gs://demo-stopiq.appspot.com' : null,
      );

  static Future<TransportFirebase> initialize({
    required bool emulator,
    required String host,
    FirebaseOptions? options,
    String? databaseUrl,
  }) async {
    // Deliberately default, including demo mode. Never load native production
    // options in demo: callers must supply the synthetic project options.
    if (emulator && options?.projectId != 'demo-stopiq') {
      throw StateError(
        'Emulator bootstrap requires explicit demo-stopiq options',
      );
    }
    final app = await FirebaseApps.getOrCreate(options: options);
    final clients = TransportFirebase._(app, databaseUrl, emulator);
    if (emulator) {
      await clients.auth.useAuthEmulator(
        host,
        9099,
        automaticHostMapping: false,
      );
      clients.firestore.useFirestoreEmulator(
        host,
        8080,
        automaticHostMapping: false,
      );
      clients.functions.useFunctionsEmulator(
        host,
        5001,
        automaticHostMapping: false,
      );
      clients.realtime.useDatabaseEmulator(
        host,
        9000,
        automaticHostMapping: false,
      );
      await clients.storage.useStorageEmulator(
        host,
        9199,
        automaticHostMapping: false,
      );
    }
    return clients;
  }
}
