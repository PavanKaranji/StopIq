# M3 operations and local demo

M3 adds Maps, native GPS, ordered offline upload and server ETA. Production deployment/migration was not run. M4 adds the FCM pipeline; see [NOTIFICATIONS.md](NOTIFICATIONS.md) for setup, dry-run and test commands. Keep the M2 ERP integration steps in [INTEGRATION.md](INTEGRATION.md).

## Maps and platform configuration

Use separate restricted Google Maps keys for Android, iOS and any web host. Enable **Maps SDK for Android** / **Maps SDK for iOS**, attach the required billing account, and set budget alerts/quotas. No Directions, Routes, Roads or paid snapping API is called. Map display pricing is governed by your Google Cloud account; the Flutter/location libraries add no commercial license fee.

- Android: set `MAPS_API_KEY=...` in ignored `mobile/android/local.properties`, or pass `--dart-define=GOOGLE_MAPS_API_KEY=...`. Restrict the key to the exact application ID plus SHA-1 signing certificate fingerprints; include the debug fingerprint only on a development key. API-restrict to Maps SDK for Android.
- iOS: use ignored `mobile/ios/Flutter/MapsSecrets.xcconfig` with `GOOGLE_MAPS_API_KEY = ...`, or the same dart define. Restrict to the actual bundle identifier and Maps SDK for iOS. AppDelegate reads the platform setting, then the compiled define. Minimum iOS 15; Android API 24.
- Host web integration: load the Google Maps JavaScript SDK in the host before Flutter bootstrap, using a separate HTTP-referrer restricted key. The standalone native entrypoints are the M3 device targets. Desktop maps show an explicit unsupported-platform message.
- Never commit keys, secret define files, keystores or service accounts. Maps keys are necessarily embedded in client binaries; platform/API restrictions are the protection, not hiding the literal in Dart. Do not print secrets in build logs.
- Configure the same RTDB instance for Flutter `FIREBASE_DATABASE_URL` and Functions `STOPIQ_DATABASE_URL`. Otherwise Functions uses its Firebase default instance. The demo functions explicitly select `demo-stopiq-default-rtdb`; the CLI's inferred legacy database namespace must not split grants from clients.

References: [Maps Flutter setup](https://developers.google.com/maps/flutter-package/config), [key security](https://developers.google.com/maps/api-security-best-practices), [Android background location](https://developer.android.com/develop/sensors-and-location/location/permissions/background), [Geolocator](https://pub.dev/packages/geolocator), [foreground service package](https://pub.dev/packages/flutter_background_service).

## Run locally

From the repository root:

```sh
npm --prefix functions ci
npm --prefix functions run build
```

Start the emulator suite in one terminal (Java 21+ is required; Android Studio's bundled JBR works):

```sh
cd functions
export JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home'
export PATH="$JAVA_HOME/bin:$PATH"
npm run serve
```

In another terminal, seed only loopback demo emulators:

```sh
cd functions
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_DATABASE_EMULATOR_HOST=127.0.0.1:9000 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 GCLOUD_PROJECT=demo-stopiq npm run seed
npm run replay:gps -- --driver driver1 --bus bus1
```

The simulator signs into Auth as the assigned driver, reads its actual named-database route, calls `startTrip`, then writes position and history points atomically under RTDB rules. It never uses Admin credentials. Use `--file /absolute/path/recorded-route.json` for an array of `{lat,lng,speed?,heading?}` points; `--type pickup|drop`, `--interval 3000`, `--limit N`, and optional `--end` are supported. The default leaves the trip active for the parent demo. Only loopback emulator hosts are permitted. Seed geometry is explicitly synthetic demo data; production recording uses GPS. Use one recording source per driver/trip at a time.

```sh
cd mobile
flutter pub get
flutter run -t lib/main.dart --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=EMULATOR_HOST=10.0.2.2
# Driver-only shell: -t lib/main_driver.dart
```

The emulator shell creates `stopiq-emulator` with demo options and overrides all shared Firebase providers. Android disables Firebase resource auto-initialization when the emulator define is true, so a bundled production google-services file cannot silently replace demo project identity.

Set the development Maps key through local platform configuration above. Android emulators use `10.0.2.2`; iOS Simulator uses `127.0.0.1`. For a USB Android device, `adb reverse tcp:9099 tcp:9099` (and 5001, 8080, 9000) permits the loopback define. Do not expose demo emulators to the public network. Accounts `driver1`, `parent1`, `adminA` (plus the other M2 seeded accounts) use `@demo.stopiq.test`, password `Emulator-only-123!`.

Parent1 tracks route1 students, parent2 route2, parent3 branchB/route3. Select a child to change buses. For a multi-bus family demo, update the emulator ERP guardian fixtures and reconcile; do not forge membership in client UI. Start AM/PM from the driver screen, confirm permissions, open the next-stop roster to mark individual/bulk attendance, complete or skip stops, then end the trip.

## Tracking, recovery and ETA

A confirmed trip persists its identity and public Firebase configuration in preferences. Android runs the Geolocator stream inside `flutter_background_service` with a location foreground service and persistent notification; iOS uses CoreLocation continuous updates with the location background mode. There is no promise of automatic recovery from an explicit force-stop or iOS force-quit: reopen the app and resume the assigned trip. Android watchdog restart is best-effort under OS/OEM restrictions; reboot auto-start is disabled. If Always/background permission is declined, the UI warns and offers foreground operation.

Samples are throttled to 3 seconds moving / 15 seconds stopped; below 20% battery, 5 / 30 seconds. Battery mode also lowers requested accuracy. Samples with accuracy worse than 100 m are not uploaded. Native OS delivery can be slower. GPS-off, permission loss, low battery and upload failures surface in the driver view/notification. SQLite persists samples before network upload; sequential acknowledgement deletes only successfully uploaded rows. Restart reuses the trip and pending end intent. A server trip already in `closing` retries the end callable directly because its telemetry grant may already be revoked; it never reopens GPS. End stops capture, flushes the queue, then invokes the idempotent callable; if offline, completion remains pending and the warning says so. Do not clear app data or uninstall with a pending trip. The server grant lasts eight hours; a queue beyond that authorization window needs operator investigation and must not bypass rules. Pending data is kept locally, not silently discarded. Local queue data uses the OS app sandbox; acknowledged points are removed. Production retention/backup policy for server trip traces must be set before rollout.

`capturedAt` is measured GPS time; `ts` is server receive time. The parent uses capture time and marks telemetry stale after 60 seconds, even during old-point replay. `seq` and `pointId` are monotonic per durable recorder; the atomic position/history write and rules prevent rewind or mutation of recorded coordinates. `points` is driver/admin-only; parents read the active position and ETA, not the history trace or access grant.

ETA projects the bus and each remaining stop onto the recorded polyline, sums Haversine segment lengths, and adds perpendicular offsets. Remaining metres are `busOffset + max(0, stopAlong - busAlong) + stopOffset`; with fewer than two route vertices it falls back to Haversine distance. Speed is an EWMA (`0.25 × measured + 0.75 × prior`), initially 20 km/h and clamped to 2–30 m/s for ETA. Travel seconds = remaining metres / smoothed speed + 20 seconds per preceding remaining stop. ETA writes are limited to one per 10 seconds; samples over 60 seconds old update history only. Stop order/geometry must reflect travel direction. Loops, off-route travel, traffic and GPS gaps reduce accuracy; this is an estimate, not a promise. Directions/Routes integration is a future optional decision, never invoked here.

History recomputes distance from ordered points at end, ignores implausible jumps over 60 m/s, counts stationary intervals capped at 60 seconds across gaps, and records duration from server start to first close request. Delay summary is stationary time beyond a 20-second allowance per route stop, rounded to minutes, not a traffic prediction or measured schedule lateness. Duplicate/reordered triggers do not double count samples. No geofence events or FCM sends are added by M3.

## Verification commands

```sh
cd mobile
flutter analyze
flutter test
cd ../packages/stopiq_transport
flutter analyze
flutter test
cd ../../functions
npm run lint
npm run build
npm run test:contracts
npm run test:emulators
npm run test:smoke
```

## Native build verification

Android debug and unsigned iOS Simulator compilation passed on 28 November 2026, using Xcode 26.4.1, Android SDK 36 and CocoaPods 1.16.2. This verifies compilation, not map rendering, signing or background behavior on a device.

Use a normal local checkout outside iCloud for native builds. In this workspace, iCloud attached Finder/resource-fork metadata to generated frameworks and an old CMake cache stalled Android compilation. An existing global Flutter setting also redirected build output to an unrelated path. Verification used a temporary source copy excluding `.cxx`, `.gradle`, `.dart_tool`, `build`, `Pods`, `.symlinks` and `ephemeral`, and an empty isolated configuration directory; the user's global Flutter setting was left unchanged. Resolve dependencies in the local copy before building:

```sh
# From mobile/ in the local checkout; choose an empty config directory.
mkdir -p /tmp/stopiq-m3-flutter-config
export XDG_CONFIG_HOME=/tmp/stopiq-m3-flutter-config
flutter pub get
flutter build apk --debug --dart-define=USE_FIREBASE_EMULATORS=true
flutter build ios --simulator --debug --no-codesign --dart-define=USE_FIREBASE_EMULATORS=true
```

CocoaPods must be available in that shell. On the verification machine it was installed under rbenv Ruby 3.2.2, so the iOS command used `PATH="$HOME/.rbenv/shims:$PATH" RBENV_VERSION=3.2.2`. The Podfile applies narrowly scoped compatibility adjustments for the existing pinned Firebase iOS SDK and modern Xcode; see [DECISIONS.md](DECISIONS.md). Release builds still require the production Firebase configuration, restricted Maps key and signing setup.

See [DEVICE_TEST_PLAN.md](DEVICE_TEST_PLAN.md) for the physical-device release gate and [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) for console declarations.

## M5 admin operations

See [OPERATIONS.md](OPERATIONS.md) for full seed, real CRUD/assignment/history workflows, CSV/PDF exports, expiry reminders, retention/privacy, signing IAM and test commands. The M5 web build uses `python3 mobile/tool/build_web.py` (from any directory) with GOOGLE_MAPS_API_KEY supplied in the environment; its generated output is under mobile/build/web. All Firebase web options are dart-defines. No key is stored in source. The earlier native-build evidence above is historical; current verification is in [M5_REPORT.md](M5_REPORT.md).

## M6 operational preparation

Default APP_ENV=dev now selects demo emulators. Use explicit matching staging/prod configurations as in RELEASE_PREPARATION.md; host mounts must set APP_ENV. Release sender activation now requires a short per-tenant live lease in addition to the global flag. See MONITORING.md for alert/kill-switch setup, LOAD_REHEARSAL.md for synthetic tests/costs, CUTOVER.md for migration history/rollback, and GO_NO_GO.md for what remains unverified. No production action was performed.
