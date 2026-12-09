import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_bootstrap.dart';

const options = FirebaseOptions(
  apiKey: 'synthetic-only',
  appId: 'synthetic-app',
  messagingSenderId: '123',
  projectId: 'demo-stopiq',
  storageBucket: 'demo-stopiq.appspot.com',
  databaseURL: 'https://demo-stopiq-default-rtdb.firebaseio.com',
);

class EmptyNativeFirebase extends TestFirebaseCoreHostApi {
  final List<String> calls;
  EmptyNativeFirebase(this.calls);
  @override
  Future<List<PigeonInitializeResponse?>> initializeCore() async => [];
  @override
  Future<PigeonInitializeResponse> initializeApp(
    String name,
    PigeonFirebaseOptions options,
  ) async {
    calls.add('initialize:$name');
    return PigeonInitializeResponse(
      name: name,
      options: options,
      pluginConstants: {},
    );
  }

  @override
  Future<PigeonFirebaseOptions> optionsFromResource() async =>
      throw StateError('Demo must never load native project options');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'default app exists before all real SDK emulator delegates are configured',
    () async {
      final calls = <String>[];
      TestFirebaseCoreHostApi.setup(EmptyNativeFirebase(calls));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMessageCodec();
      const prefix =
          'dev.flutter.pigeon.firebase_auth_platform_interface.FirebaseAuthHostApi';
      for (final name in [
        'registerIdTokenListener',
        'registerAuthStateListener',
      ]) {
        messenger.setMockMessageHandler(
          '$prefix.$name',
          (_) async => codec.encodeMessage(['test.$name']),
        );
        messenger.setMockMethodCallHandler(
          MethodChannel('test.$name'),
          (_) async => null,
        );
      }
      for (final channel in [
        '$prefix.useEmulator',
        'dev.flutter.pigeon.firebase_storage_platform_interface.FirebaseStorageHostApi.useStorageEmulator',
      ]) {
        messenger.setMockMessageHandler(channel, (_) async {
          expect(Firebase.app().options.projectId, 'demo-stopiq');
          calls.add(channel.split('.').last);
          return codec.encodeMessage([null]);
        });
      }
      // Real SDK reproduction, without a default app hidden in the test fixture.
      final named = await Firebase.initializeApp(
        name: 'old-demo',
        options: options,
      );
      expect(
        () => FirebaseFirestore.instanceFor(
          app: named,
          databaseId: 'transport',
        ).useFirestoreEmulator('127.0.0.1', 8080),
        throwsA(
          isA<FirebaseException>().having((e) => e.code, 'code', 'no-app'),
        ),
      );
      final clients = await TransportFirebase.initialize(
        emulator: true,
        host: '127.0.0.1',
        options: options,
        databaseUrl: options.databaseURL,
      );
      expect(clients.app.name, '[DEFAULT]');
      for (final app in [
        clients.auth.app,
        clients.firestore.app,
        clients.functions.app,
        clients.realtime.app,
        clients.storage.app,
      ]) {
        expect(app, clients.app);
      }
      expect(clients.firestore.databaseId, 'transport');
      expect(clients.firestore.settings.host, '127.0.0.1:8080');
      expect(clients.firestore.settings.sslEnabled, false);
      expect(calls, [
        'initialize:old-demo',
        'initialize:[DEFAULT]',
        'useEmulator',
        'useStorageEmulator',
      ]);
    },
  );
  test('emulator startup requires explicit synthetic options', () async {
    await expectLater(
      TransportFirebase.initialize(emulator: true, host: '127.0.0.1'),
      throwsStateError,
    );
    await expectLater(
      TransportFirebase.initialize(
        emulator: true,
        host: '127.0.0.1',
        options: const FirebaseOptions(
          apiKey: 'no',
          appId: 'no',
          messagingSenderId: 'no',
          projectId: 'not-demo',
        ),
      ),
      throwsStateError,
    );
  });
}
