# M3 release checklist

**Physical-device background tracking is still a release gate.** Automated tests are not proof of screen-off/OEM behavior. No store declaration, key, release signing, production deployment or production migration was submitted by this work.

## Configuration

- [ ] Separate Android/iOS Maps keys, SDK APIs enabled, billing/quota alerts, package+SHA-1 / bundle-ID restrictions verified; no unrestricted keys or secrets in source.
- [ ] Production Firebase platform files and `FIREBASE_DATABASE_URL` / Functions `STOPIQ_DATABASE_URL` point to the same intended instance; named Firestore `transport`, rules and indexes staged and verified.
- [ ] Real application/bundle IDs, Android release keystore/signing (the existing debug signing configuration must be replaced), iOS signing/provisioning and deployment targets confirmed.
- [ ] VidyaNexus StudentTransport patch, gateway executor, trusted claims provisioning, guardian sync and source change publishing completed in the host repo per M2 integration notes.
- [ ] Review retention for RTDB history samples and Firestore history, local offline buffers, backups, deletion requests and user-facing privacy policy. Do not retain precise trip traces indefinitely by accident.
- [ ] Record results for every row of [DEVICE_TEST_PLAN.md](DEVICE_TEST_PLAN.md), including one battery-restrictive Android OEM and supported iOS versions.

## Android / Play Console

The manifest declares coarse/fine/background location, foreground service + foreground-service location type, notification visibility, internet and wake lock. The service is not exported and survives task removal where Android/OEM policy permits. Start it only after a foreground driver action and location consent. Android 11+ background permission is a separate Settings flow after foreground permission; precise location is required for useful results. The app offers a decline/foreground-only choice and battery guidance; it does not request blanket battery-optimization exemption.

- [ ] Complete Play Console **Background location** declaration: active school-bus journey sharing is a core driver feature; assigned families need the location when the driver's screen is off. Explain why foreground-only capture is insufficient.
- [ ] Supply a review video showing the prominent disclosure **before** runtime permission, the foreground permission, separate background Settings grant, Start Trip, persistent notification with screen off, and End Trip stopping capture.
- [ ] Complete the **foreground service / location** declaration and any applicable target-SDK policy forms using the actual release artifact. Do not declare messaging/geofencing delivery as shipped in M3.
- [ ] Data safety form/privacy policy must accurately disclose precise location, account/guardian identifiers, trip history, school access, service providers, retention/deletion and encryption in transit.
- [ ] Explain denied permission, approximate location, GPS-off, battery saver, OEM process restrictions and force-stop behavior in help material. Verify notification permission denial on Android 13+ still yields truthful app warnings and compliant service visibility.

Prominent disclosure in code: “StopIQ shares your bus location with assigned families and school transport staff while a trip is active, including when the screen is off or the app is in the background. Location points are buffered on this device when offline. Tracking stops when the trip ends.” Route recording also requires explicit driver consent and visible recording indication; it is submitted for admin approval before assignment.

References: [background location permission](https://developer.android.com/develop/sensors-and-location/location/permissions/background), [foreground service types](https://developer.android.com/develop/background-work/services/fgs/service-types#location), [Play background location policy](https://support.google.com/googleplay/android-developer/answer/9799150).

## iOS / App Store

`UIBackgroundModes` includes `location`. The When In Use → Always flow explains active-trip sharing and permits foreground fallback. The native location indicator is shown during background updates. The app cannot restart continuous tracking after a user force-quits it; reopening resumes the existing assigned trip.

Permission strings in `Info.plist`:

- `NSLocationWhenInUseUsageDescription`: “StopIQ uses precise location to record your bus route and share the active trip with assigned families.”
- `NSLocationAlwaysAndWhenInUseUsageDescription`: “Allow location during an active bus trip so assigned families can see the bus while the screen is locked or another app is open. Sharing stops when the trip ends.”
- Legacy `NSLocationAlwaysUsageDescription` expresses the same active-trip purpose.

- [ ] App Review notes explain continuous school transport location, explicit Start/End controls, the background indicator, offline buffering, decline behavior and force-quit limitation.
- [ ] Provide reviewer driver/parent accounts and a reproducible staging route; do not provide production student accounts. Demonstrate child-scoped reads and completed trip history.
- [ ] App Privacy labels, privacy policy, SDK privacy manifests and required-reason API declarations match the resolved plugin versions and actual data processing. Inspect the release archive; package installation alone is not evidence of compliance.
- [ ] Verify Always authorization and Precise Location toggles on physical devices. No silent push, FCM delivery or geofence notification is included in M3.

Reference: [Apple background location](https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background).


## M4 notification release gates

- [ ] Correct Firebase project/sender platform files; HTTP v1 enabled; runtime FCM/Auth/Firestore/RTDB/PubSub IAM verified.
- [ ] APNs .p8 uploaded with correct Key ID/Team ID; bundle identifier and signing profile have Push Notifications and Time Sensitive Notifications. Debug development and release production APNs environments verified.
- [ ] Firestore `transport` rules/indexes, Eventarc/PubSub triggers and scheduled retry/stale worker deployed and monitored.
- [ ] Dry-run full-trip sequence and broadcast scope verified in staging before setting `NOTIFICATIONS_DRY_RUN=false`.
- [ ] Android 13+/iOS permission rationale, data/background-message handling, channel icons/colors/grouping and trip-specific deep links verified on physical devices.
- [ ] Store privacy/data-safety disclosures include device token/locale/version/lastSeen, student names in notifications, preferences, notification history and retention. Reviewers receive test accounts and notification/SOS scenario instructions.
- [ ] App quiet-hours bypass applies only to safety; SOS/time-sensitive behavior is tested with OS Focus/notification controls and documented for operators. SOS is not a replacement for emergency calling.
- [ ] Dead letters, ambiguous sends, token-pruning metrics and pending outbox age have an owner/alert policy; signed native release tested.

## M5 gates — no production deployment performed

- [ ] Merge/test the host M5 Data Connect staff/link operations and confirm branch identity mapping.
- [ ] Configure private Storage bucket and least-privilege object access + signBlob permission; validate signed expiry and bucket CORS for the actual admin web origin.
- [ ] Install/validate the supplied named-database and Storage/RTDB rules/indexes in staging; check every admin query combination.
- [ ] Set office number, masked/direct/call-through policy, provider-managed proxy number if used, branch time zone and all retention periods. Rehearse dry-run before enabling cleanup.
- [ ] Establish verified privacy-request, ERP/Auth deletion, audit-note review, backup and external-export handling.
- [ ] Verify Scheduler/Eventarc/PubSub, 30/7-day reminder delivery, nightly totals and dead-letter/failed-job monitoring.
- [ ] Complete M5 accessibility/document/report checks and rerun physical M3/M4 GPS/push checks after FlutterFire alignment.
- [ ] Configure separate referrer-restricted Maps JavaScript key, Firebase web options and authorized Auth origin for admin web; keep all key/config files out of source control.

## M6 release candidate preparation

Follow [RELEASE_PREPARATION.md](RELEASE_PREPARATION.md), [STORE_MATERIAL.md](STORE_MATERIAL.md), [PILOT.md](PILOT.md) and the single [GO_NO_GO.md](GO_NO_GO.md) checklist. Version 0.6.0+6 remains unreleased. Namespaced claims, App Check, dependency changes and project-flavor guards require the existing physical M3/M4 matrix again. No store upload, production deployment or real-user send is authorized by this checklist.
