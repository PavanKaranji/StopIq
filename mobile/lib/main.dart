import 'release_environment.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:stopiq_transport/stopiq_transport.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() => bootstrapStopIQ();

Future<void> bootstrapStopIQ({bool driverOnly = false}) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize SharedPreferences
  final prefs = await SharedPreferences.getInstance();

  // Emulator mode never contacts the configured production project.
  final app = await Firebase.initializeApp(
    name: useEmulators ? 'stopiq-emulator' : null,
    options: useEmulators
        ? FirebaseOptions(
            apiKey:
                'AIzaSy000000000000000000000000000000000', // Deliberately fake demo key.
            appId: defaultTargetPlatform == TargetPlatform.iOS
                ? '1:1234567890:ios:00000000000000000000000000000000'
                : '1:1234567890:android:00000000000000000000000000000000',
            messagingSenderId: '1234567890',
            projectId: 'demo-stopiq',
            databaseURL: 'https://demo-stopiq-default-rtdb.firebaseio.com',
            storageBucket: 'demo-stopiq.appspot.com',
          )
        : kIsWeb
        ? const FirebaseOptions(
            apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
            appId: String.fromEnvironment('FIREBASE_APP_ID'),
            messagingSenderId: String.fromEnvironment(
              'FIREBASE_MESSAGING_SENDER_ID',
            ),
            projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
            authDomain: String.fromEnvironment('FIREBASE_AUTH_DOMAIN'),
            storageBucket: String.fromEnvironment('FIREBASE_STORAGE_BUCKET'),
            databaseURL: String.fromEnvironment('FIREBASE_DATABASE_URL'),
          )
        : null,
  );
  validateReleaseEnvironment(
    appEnvironment,
    useEmulators,
    app.options.projectId,
    const String.fromEnvironment('FIREBASE_PROJECT_ID'),
  );
  if (!useEmulators) {
    await FirebaseAppCheck.instanceFor(app: app).activate(
      androidProvider: AndroidProvider.playIntegrity,
      appleProvider: AppleProvider.appAttest,
      webProvider: ReCaptchaV3Provider(
        const String.fromEnvironment('APP_CHECK_WEB_SITE_KEY'),
      ),
    );
  }
  final auth = FirebaseAuth.instanceFor(app: app);
  final firestore = FirebaseFirestore.instanceFor(
    app: app,
    databaseId: 'transport',
  );
  final functions = FirebaseFunctions.instanceFor(app: app);
  final realtime = FirebaseDatabase.instanceFor(
    app: app,
    databaseURL: useEmulators
        ? 'https://demo-stopiq-default-rtdb.firebaseio.com'
        : const String.fromEnvironment('FIREBASE_DATABASE_URL'),
  );
  if (useEmulators) {
    await auth.useAuthEmulator(emulatorHost, 9099, automaticHostMapping: false);
    firestore.useFirestoreEmulator(
      emulatorHost,
      8080,
      automaticHostMapping: false,
    );
    functions.useFunctionsEmulator(
      emulatorHost,
      5001,
      automaticHostMapping: false,
    );
    realtime.useDatabaseEmulator(
      emulatorHost,
      9000,
      automaticHostMapping: false,
    );
  }

  // Consistent system UI settings
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        firebaseAuthProvider.overrideWithValue(auth),
        firestoreProvider.overrideWithValue(firestore),
        functionsProvider.overrideWithValue(functions),
        realtimeProvider.overrideWithValue(realtime),
        driverOnlyProvider.overrideWithValue(driverOnly),
      ],
      child: const StopIQApp(),
    ),
  );
}
