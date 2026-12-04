# Release preparation — 0.6.0+6

This is an unreleased candidate, not an approved production release. No signed store upload or production deployment was performed. Changelog: CHANGELOG.md. Increment the build number for every Play/TestFlight artifact; record source/lockfile hashes, tool versions and private signing identity in the release ticket.

## Flavors and project binding

Flavors are **compile-time Dart configurations** (`APP_ENV=dev|staging|prod`), not separate Android productFlavors/iOS bundle identifiers. This keeps the existing app running; simultaneous installation of multiple flavors would require separately registered bundle/application IDs and native schemes as a future packaging choice. Every flavor must use its own Firebase project/config. Default dev selects demo-stopiq emulators and cannot silently use a real project.

| Flavor | Project | Configuration |
|---|---|---|
| dev | demo-stopiq, loopback only | copy mobile/config/dev.example.json to ignored dev.json; USE_FIREBASE_EMULATORS=true |
| staging | owner-created dedicated project, use a `-staging` suffix for rehearsal tools | ignored staging.json, matching native Google services files, synthetic users only |
| prod | existing verified VidyaNexus production project | ignored prod.json, never used by M6 execution |

Copy the relevant example JSON and fill **public** Firebase options, database URL, restricted Maps key and App Check web site key. Keep signing/server credentials out of dart-defines. Select matching `mobile/android/app/google-services.json` and `mobile/ios/Runner/GoogleService-Info.plist` from the flavor's Firebase project. The build wrapper compares project IDs before compiling non-dev native artifacts; startup independently validates project/environment. Configure the main and driver-only entrypoints with the same definitions. Host VidyaNexus must pass APP_ENV explicitly when mounting the shared module.

```sh
python3 tools/release/build.py dev apk --config mobile/config/dev.json
# Prints a compile plan only. Add --execute to build locally; it never uploads.
python3 tools/release/build.py staging appbundle --config mobile/config/staging.json
python3 tools/release/build.py staging ios --simulator --config mobile/config/staging.json
python3 tools/release/build.py staging ipa --config mobile/config/staging.json
```

For web, use `mobile/tool/build_web.py --dart-define-from-file=config/staging.json` with GOOGLE_MAPS_API_KEY in the environment so the generated HTML includes the restricted map loader. The generic wrapper compiles web but does not inject that script. Register authorized Auth domains and App Check origins. Never share a native unrestricted key with web.

## Android signing and Play preparation (owner actions; not run)

1. Register the final application ID and upload-key ownership/recovery process. Create/store the upload keystore in the institution's secret store; do not paste passwords in commands or commit it.
2. Create ignored `mobile/android/key.properties` with storeFile (absolute keystore path), storePassword, keyAlias, keyPassword. M6 removes debug-key signing from release builds; the wrapper requires this file for non-dev APK/AAB.
3. Register release/upload SHA certificates with Firebase Auth, Play Integrity and Maps restrictions. Enable Play App Signing and document who owns the upload key.
4. Build the staging AAB with the wrapper, inspect signing using Android tooling, install through a **closed/internal test track** with synthetic accounts, complete DEVICE_TEST_PLAN.md. Then prepare the production candidate only under separate approval.
5. Review manifest permissions, foregroundServiceType=location, persistent notification, prominent background disclosure, privacy URL and video evidence. Submit no store declaration until the physical feature and denial path have been observed.

## iOS signing and TestFlight preparation (owner actions; not run)

1. Register bundle ID/team, Distribution certificate and App Store provisioning profile. In Runner target select the correct team and signed profile; use a private ExportOptions.plist for distribution. Simulator success does not validate these.
2. Enable Background Modes/location, Push Notifications, App Attest and the required APNs/Time Sensitive capability. Set the App Attest environment entitlement to the provisioning environment. Register APNs key in the correct Firebase project; configure staging/production identities independently.
3. Open `mobile/ios/Runner.xcworkspace`, install pods from the committed lockfile, archive with the staging definitions/config and validate signing/privacy manifests. Upload to TestFlight only after owner approval, with synthetic reviewer accounts and a documented route demo.
4. Exercise When In Use→Always, denial, screen lock, force quit, background service recovery, App Check, foreground/background/terminated pushes and badge/deep links on real devices. Do not infer acceptance from unsigned compilation.

## Server flags and kill switches

Privileged release configuration is **server-only** at `transport/tenants/T/config/release`:

```json
{"notificationMode":"dry_run","acceptNewTrips":true,"liveUntil":0}
```

Global NOTIFICATIONS_DRY_RUN defaults true. Actual FCM requires global false **and** tenant notificationMode=live **and** a liveUntil epoch-millisecond lease within the next 24 hours; emulators stay dry regardless. This must be changed by the authorized release operator, not by the admin app. A staging/production flag change is not performed here. All queued sends recheck the tenant gate before each multicast chunk. Dry-run messages are marked processed, so switching to live never replays old would-send traffic automatically.

Kill sending: set notificationMode=dry_run (or remove/expire liveUntil), then restore global dry-run at the next approved configuration rollout. An already-issued multicast cannot be recalled; current chunk is the maximum unavoidable in-flight window. Kill new trips: set acceptNewTrips=false; active trip recovery/end remains available. Do not shut off active GPS mid-journey until the school has safely switched to its previous process. PILOT.md defines the operational handoff.

Cloud Functions App Check enforcement defaults on outside emulators; staging observation can explicitly set STOPIQ_APP_CHECK_ENFORCE=false temporarily. Never leave that override in a production release. Enable database/Storage enforcement in console after staged token metrics and physical recovery pass. No live enforcement/configuration was applied here.
