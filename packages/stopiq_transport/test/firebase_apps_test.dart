import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_apps.dart';

const options = FirebaseOptions(
  apiKey: 'fake',
  appId: 'fake-app',
  messagingSenderId: '123',
  projectId: 'demo-stopiq',
);

class NativeApps extends TestFirebaseCoreHostApi {
  int created = 0;
  PigeonInitializeResponse response(String name) => PigeonInitializeResponse(
    name: name,
    options: PigeonFirebaseOptions(
      apiKey: 'fake',
      appId: 'fake-app',
      messagingSenderId: '123',
      projectId: 'demo-stopiq',
    ),
    pluginConstants: {},
  );
  @override
  Future<List<PigeonInitializeResponse?>> initializeCore() async => [
    response('[DEFAULT]'),
    response('hot-restart-phone'),
  ];
  @override
  Future<PigeonInitializeResponse> initializeApp(
    String name,
    PigeonFirebaseOptions options,
  ) async {
    created++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return response(name);
  }

  @override
  Future<PigeonFirebaseOptions> optionsFromResource() async =>
      throw StateError('unexpected');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'hydrates hot-restart native app and coalesces concurrent named creates',
    () async {
      final native = NativeApps();
      TestFirebaseCoreHostApi.setup(native);
      final old = await FirebaseApps.getOrCreate(
        name: 'hot-restart-phone',
        options: options,
      );
      expect(old.name, 'hot-restart-phone');
      expect(native.created, 0);
      final apps = await Future.wait(
        List.generate(
          12,
          (_) => FirebaseApps.getOrCreate(name: 'phone', options: options),
        ),
      );
      expect(native.created, 1);
      expect(apps.every((app) => app.name == 'phone'), true);
      await FirebaseApps.getOrCreate(name: 'phone', options: options);
      expect(native.created, 1);
      await expectLater(
        FirebaseApps.getOrCreate(
          name: 'phone',
          options: const FirebaseOptions(
            apiKey: 'fake',
            appId: 'other',
            messagingSenderId: '123',
            projectId: 'another-project',
          ),
        ),
        throwsStateError,
      );
    },
  );
}
