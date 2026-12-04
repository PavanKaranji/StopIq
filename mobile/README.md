# StopIQ standalone shell

The feature implementation lives in `../packages/stopiq_transport`. This app initializes Firebase and mounts the shared package.

- Full app entrypoint: `lib/main.dart`.
- Driver-only entrypoint: `lib/main_driver.dart` (canonical driver claims required).
- Both share the VidyaNexus Firebase identity and named Firestore database `transport`.

```sh
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=EMULATOR_HOST=127.0.0.1
flutter run -t lib/main_driver.dart --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=EMULATOR_HOST=127.0.0.1
```

Use `10.0.2.2` for the Android emulator. Start/seed Firebase emulators first. Emulator accounts, host mounting, sync, migration and validation commands: [INTEGRATION.md](../docs/INTEGRATION.md). Real map/GPS-background/FCM work remains M3+.
