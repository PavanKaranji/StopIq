# M4 — FCM notification pipeline

Implemented on **28 November 2026 (Asia/Kolkata)**. M4 only; maps/GPS capture, sampling and trip history behavior are unchanged. No production deployment, production migration or real push was performed.

## Delivered

- Callable token registration/rotation/logout in named Firestore `transport`, one document per user/device, metadata and token ownership transfer; multiple devices; invalid/unregistered-token pruning.
- Independent 2nd-generation trip, attendance, route, RTDB position/ETA triggers, plus scheduled stale-driver detection. Deterministic domain outbox, Schmitt-band approach detection with permanent per-trip latches, Pub/Sub fan-out and sending.
- All eleven events: trip started, approaching, arrived, boarded, dropped, delayed, route changed, ended, stale driver, SOS and admin broadcast. Automatic delay compares ETA to scheduled stop time in the configured time zone; a driver-reported delay is separately labelled in its text. One delay alert per trip.
- Current ERP snapshot → guardian deduplication, scoped Auth checks, one message containing sibling names per event, multiple-device multicast, server preferences/child mute/quiet hours, English/Kannada templates. SOS/stale safety alerts target authorized admins and bypass app quiet-hour preferences.
- Device rationale, high-importance Android categories, stable event identifiers and trip grouping, APNs alerts/time-sensitive SOS/approaching, badge clearing, foreground/background/terminated handling, trip-specific parent deep links and admin SOS detail.
- Real inbox/read state, parent settings, admin route/branch/all broadcast preview and confirmation, server rate limit, 24-hour delivery counters, dead letters and dry-run payload audit.
- Deleted the old log-only `notifyTripDelay`/`onAttendanceWrite` handlers; replaced fixed unread counts, preference switches and the driver delay simulation.

## Verification

- Shared package analysis clean; 12 tests pass (including stable notification identifiers).
- Mobile analysis clean; 15 existing lifecycle/widget tests pass with real-inbox dependencies isolated in tests.
- Functions lint/build pass. Emulator suite: 38 tests pass, including ten M4 domain/integration/rules groups.
- Actual-trigger smoke passes: authenticated assigned-driver GPS simulator → started, approaching, arrived, boarded, dropped, ended → Pub/Sub → exactly six event logs and six grouped parent inbox entries. Replaying the position and end command creates no duplicate sends. Dry-run payloads only.
- Android debug APK and unsigned iOS Simulator app compile successfully in the isolated local build copy. iOS property lists/project/entitlements validate. Physical-device delivery and signed release builds remain unrun.

Tests cover both languages for every template; threshold flapping/hysteresis; deterministic scope/stop keys; sibling deduplication; quiet hours crossing midnight; child mute; time-zone/overnight schedule delay; token retry/pruning; inbox/token/audit authorization; SOS recipients; broadcast permissions/rate limiting; guardian revocation; ambiguous-send quarantine; token-rotation ownership; delayed-consumer geofence catch-up; and full emulator trigger wiring.

## Files changed

Shared package:

- New `lib/src/notifications/{notification_client,notification_lifecycle,notification_screens,notification_trip_screen}.dart` and `test/notification_test.dart`.
- `pubspec.yaml`, `pubspec.lock`, `lib/stopiq_transport.dart`, `lib/src/app.dart`, `lib/src/integration/transport_module.dart`.
- `lib/src/core/{router/router,widgets/notification_bell}.dart`.
- Auth repository/provider; parent home; admin dashboard; driver home/student screens.

Native shell:

- `mobile/pubspec.lock`, `mobile/test/widget_test.dart` and regenerated plugin registrants.
- Android app Gradle, main manifest, `ic_stat_stopiq.xml`, notification color resource.
- iOS AppDelegate, Info.plist, Runner.entitlements, Xcode project and Podfile.lock.

Backend:

- New `functions/src/notifications/{domain,service,triggers}.ts`, `functions/test/notifications.test.cjs`.
- `functions/src/index.ts`, `functions/test/transport.test.cjs`, package/lock files.
- New `functions/scripts/{notification-smoke,send-test-push}.cjs`.
- `firestore.rules`, `firestore.indexes.json`.

Docs: this report, `NOTIFICATIONS.md`, `DECISIONS.md`, `INTEGRATION.md`, `RUNBOOK.md`, `RELEASE_CHECKLIST.md`, `DEVICE_TEST_PLAN.md`, `STOPIQ_STATUS.md`; the M3 report is labelled historical. Paths above are relative to the workspace, with shared-package paths under `packages/stopiq_transport`. This workspace has no Git metadata for an authoritative diff.

## Configuration and remaining P0

See [NOTIFICATIONS.md](NOTIFICATIONS.md) for Firebase/APNs, IAM, thresholds, dry-run and real-device test commands. Production requires APNs credentials, matching platform project/sender identifiers, signed Push/Time Sensitive capabilities, deployed rules/indexes/triggers and Pub/Sub/Scheduler permissions. Real sending remains disabled unless `NOTIFICATIONS_DRY_RUN=false` is explicitly configured.

Physical Android/iOS pushes were not run: foreground/background/terminated, permission denial, Doze/battery saver, time-sensitive/Focus, badge clearing, logout/account-switch/token rotation, sibling/multi-device delivery, Kannada layout and SOS latency. Their checklist remains a release gate. Prior M2 ERP binding/cutover and M3 physical GPS/recovery gates also remain. Staging scale/load, dead-letter alerting, data retention and emergency-response operations require validation before rollout.

FCM acceptance is not device delivery. `deliveredCount` is explicitly the accepted-device count; dry-run has zero accepted deliveries. Deterministic events prevent GPS/retry duplicates. Since FCM and Firestore cannot commit atomically, ambiguous send/crash outcomes are quarantined for operator investigation rather than automatically resent; absolute exactly-once device delivery is not claimed.
