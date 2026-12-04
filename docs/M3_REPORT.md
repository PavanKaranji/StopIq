# M3 — maps, background GPS and live tracking

Verification date: **28 November 2026 (Asia/Kolkata)**.

Scope: M3 only. No production reads/writes, deployment, ERP schema changes or migration execution. At M3 acceptance, notification delivery was deferred; M4 now implements it in [M4_REPORT.md](M4_REPORT.md).

## Delivered

- Shared Google Maps route/stop/bus widgets, numbered markers, interpolated movement/heading, follow/recenter and dark/light presentation; replaced parent, fleet, guided-setup and route-review painted maps.
- Real GPS recorder, 8 m Douglas–Peucker simplification, confirmed long-press/drag stops, dwell suggestion, ordered preview/submission, and admin map editing with active-trip guards.
- Android location foreground service and persistent notification; iOS continuous CoreLocation/background capability; sequential permission explanation, denial fallback and battery guidance. SQLite queue, adaptive sampling, process-restart identity, persisted pending end and scoped upload.
- Real driver start → location → attendance → ordered completion/skip → guarded end. End flushes before finalizing; history stores distance/duration/stationary/delay summary. Parent uses real RTDB coordinates/heading/ETA, capture-time freshness, child selection and attendance-derived dropped status.
- Server ETA uses along-polyline Haversine progress, smoothed speed and dwell allowance, throttled to ten seconds; duplicate triggers do not duplicate distance. No paid Directions/Routes/Roads API and no new notification sender.
- Emulator-only authenticated route replay. The full smoke test discovered/fixed a Functions/seed RTDB namespace mismatch that unit-level service tests could not expose. The native emulator shell also uses a named demo Firebase app and disables Android resource auto-initialization, preventing native production configuration from overriding the demo options.

## Verification

- `mobile`: `flutter analyze` clean; **15 tests pass**.
- Shared package: `flutter analyze` clean; **11 tests pass**.
- Functions ESLint and TypeScript build pass; Data Connect contract check passes.
- Firebase emulator suite: **28 test groups pass** (named Firestore authorization, RTDB ownership/validation, lifecycle, ERP sync and new ETA/metrics coverage).
- Real Functions emulator smoke passes: Auth → start/attendance → authenticated GPS replay → actual RTDB trigger → ETA → stop completion → end; existing Pub/Sub ERP sync also passes.
- Native compilation passes: Android debug APK and unsigned iOS Simulator app (Xcode 26.4.1), including the final recorder sampling adjustment. Builds ran from a local temporary copy with isolated Flutter configuration to avoid this workspace's iCloud metadata and an unrelated global build-directory override. The pinned Firebase iOS SDK compatibility hooks are documented in `DECISIONS.md`; reproduction notes are in `RUNBOOK.md`. No map key was supplied and no physical journey/device behavior was tested.

Tests added/extended:

- `packages/stopiq_transport/test/tracking_test.dart`: simplification/corners, dwell detection, FIFO failure/reconstruction/concurrent flush, acknowledgement retry, adaptive intervals.
- `mobile/test/trip_lifecycle_test.dart`: end waits for native queue flush; an old trip completion cannot reset another trip. Existing start/end/restore tests remain green.
- `mobile/test/widget_test.dart`: empty assignment renders truthfully instead of a fixed sample plate.
- `functions/test/telemetry.test.cjs`: curved-route ETA, speed floor, ordered metrics, duplicate samples, stationary time and implausible jumps.
- `functions/test/transport.test.cjs`: atomic position/history authorization, immutable/monotonic samples, ETA parent ownership and server-only writes, ten-second throttle, duplicate trigger/end/skip behavior, closed-trip rejection and final history summary. Replaces the old geofence-mock assertion with explicit no-geofence coverage.
- `functions/scripts/smoke.cjs`: actual replay and trigger wiring, including RTDB namespace alignment.

## Files changed

Paths are relative to the StopIQ workspace. Generated dependency caches/build outputs are excluded; this workspace has no Git metadata for an authoritative diff.

New shared sources:

- `packages/stopiq_transport/lib/src/maps/{route_geometry,transport_map,route_editor}.dart`
- `packages/stopiq_transport/lib/src/tracking/{offline_queue,location_access,trip_tracking}.dart`
- `packages/stopiq_transport/test/tracking_test.dart`

Updated shared sources/configuration:

- `packages/stopiq_transport/pubspec.yaml`, `pubspec.lock`, `lib/stopiq_transport.dart`
- `lib/src/live/live_trip_repository.dart`
- `lib/src/features/driver/data/driver_repository.dart`
- `lib/src/features/driver/presentation/driver_providers.dart`
- `lib/src/features/driver/presentation/screens/{driver_home_screen,route_recording_screen}.dart`
- `lib/src/features/parent/presentation/parent_providers.dart`
- `lib/src/features/parent/presentation/screens/parent_home_screen.dart`
- `lib/src/features/admin/domain/bus_model.dart`
- `lib/src/features/admin/presentation/screens/{admin_fleet_dashboard_screen,guided_creation_flow_screen,manage_routes_screen,route_review_screen}.dart`
- `lib/src/core/widgets/notification_bell.dart`

The `lib/...` paths in this subsection are inside `packages/stopiq_transport`.

Native shell and tests:

- `mobile/lib/main.dart`, `mobile/pubspec.lock`
- `mobile/android/app/build.gradle.kts`, `mobile/android/app/src/main/AndroidManifest.xml`, `mobile/android/app/src/debug/AndroidManifest.xml`
- `mobile/ios/Podfile`, `mobile/ios/Podfile.lock`, `mobile/ios/Runner/{AppDelegate.swift,Info.plist}`, `mobile/ios/Runner.xcodeproj/project.pbxproj`
- `mobile/ios/Flutter/{Debug,Release}.xcconfig`
- `mobile/test/{trip_lifecycle_test,widget_test}.dart`
- Plugin registrants/dependency metadata regenerated by `flutter pub get` for the new native plugins.

Backend and rules:

- New `functions/src/{telemetry,realtime}.ts`, `functions/test/telemetry.test.cjs`, `functions/scripts/replay-gps.cjs`
- Updated `functions/src/{index,transport,live_trip}.ts`, `functions/src/erp/triggers.ts`
- Updated `functions/test/transport.test.cjs`, `functions/scripts/{seed,smoke}.cjs`, `functions/package.json`
- `database.rules.json` adds ordered point history, consistency validation, indexes and server-only ETA/metrics boundaries.

Documentation/root hygiene:

- `.gitignore`, root `analysis_options.yaml` (excludes vendored Functions Dart templates from root analysis)
- `docs/{DECISIONS,INTEGRATION,STOPIQ_STATUS}.md`
- New `docs/{RUNBOOK,RELEASE_CHECKLIST,DEVICE_TEST_PLAN,M3_REPORT}.md`

## Configuration and remaining P0

Configure restricted native Maps keys and SDK billing, Firebase URLs/regions, production identity/platform files, release signing, location/background-service console declarations, privacy/retention settings and reviewer accounts. Instructions and demo commands are in [RUNBOOK.md](RUNBOOK.md); declarations/permission text are in [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md).

Remaining release gates: physical Android/iOS background/termination/offline/battery matrix; signed native builds and actual map-key rendering; staging multi-device/scale/recovery verification; VidyaNexus connector binding/claims/change publishing and production migration/cutover from M2. Eight-hour grant expiry and pending local buffers require an operational recovery/retention policy. Notifications are explicitly deferred to M4. No production readiness claim is made.

All physical-device cases in [DEVICE_TEST_PLAN.md](DEVICE_TEST_PLAN.md) remain **not run**, including screen off, swipe-away, OS kill, airplane mode, battery saver, revoked permission, iOS Always/force-quit, and a real driven route.
