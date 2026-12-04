# M4 configuration, operation and verification

## Firebase, APNs and platform setup

1. Use the same Firebase project for Auth, named Firestore `transport`, RTDB and FCM. Install the correct Android `google-services.json` / iOS `GoogleService-Info.plist`. The FCM sender ID comes from those project files; do not embed service-account credentials in Flutter. The shared messaging adapter uses the host's default Firebase app. Demo emulators never register a real FCM token.
2. Enable Firebase Cloud Messaging HTTP v1. The Functions runtime service account needs FCM send permission (`cloudmessaging.messages.create`, normally Firebase Cloud Messaging API Admin), Firestore/RTDB access and Auth user-read permission. Grant only the runtime identities used by this project.
3. Firebase Console → Project settings → Cloud Messaging → iOS app: upload your APNs authentication `.p8` key with Key ID and Apple Team ID. Keep that private key out of this repository. Enable Push Notifications and Time Sensitive Notifications on the app identifier/signing profile; Background Modes includes remote notifications and the M3 location mode. Debug APNs environment is development; release/profile use production. Verify entitlements against the provisioning profile before archiving. Method swizzling remains enabled.
4. Android 13+ and iOS permission prompts follow the in-app rationale. Categories `stopiq_transport`, `stopiq_safety`, `stopiq_announcements` have high importance; users retain OS control. Android receives high-priority data messages and immediately renders grouped local notifications in its FCM background handler, including a trip summary; iOS receives APNs alert payloads with `thread-id`. SOS, stale-driver safety and approaching use time-sensitive presentation where applicable. Time-sensitive is not a critical-alert entitlement and does not override every OS/user setting.
5. Provision Pub/Sub topic `stopiq-notifications` and allow trigger publishers to publish to it. Deploy 2nd-gen Functions, Eventarc triggers, Cloud Scheduler job and named-database indexes/rules together through your normal release process. The scheduled worker runs once a minute for stale drivers and due retries. Secure Pub/Sub publication to service identities; clients cannot publish arbitrary events.
6. Set Functions environment `NOTIFICATIONS_DRY_RUN=true` for staging rehearsal. Real delivery requires **`NOTIFICATIONS_DRY_RUN=false`**. The default is dry-run; any Firestore emulator environment forces dry-run in the deployed handler. There is no FCM emulator. Enable monitoring for `notificationDeadLetters`, old pending events/deliveries and failed-count growth before enabling real delivery.

References: [Flutter FCM setup](https://firebase.google.com/docs/cloud-messaging/flutter/get-started), [foreground/background/terminated handling](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages), [token management](https://firebase.google.com/docs/cloud-messaging/manage-tokens), [Admin multicast API](https://firebase.google.com/docs/reference/admin/node/firebase-admin.messaging.messaging), [Apple time-sensitive notifications](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/timesensitive).

## Data and authorization

All durable notification data is in **transport**, never default Firestore:

- `tenants/{tenant}/branches/{branch}/users/{uid}/devices/{deviceId}`: server-managed token, platform, version, locale, lastSeen, UID/role/scope. Registration uses authenticated claims and a random installation ID persisted on that device. Token ownership transfers safely on account changes. Logout unregisters before Auth sign-out; if the network cannot unregister, the standalone app keeps the session and asks the user to reconnect/retry. Already accepted OS pushes cannot be recalled.
- The same user's `preferences/notifications` stores validated settings; `inbox/{eventKey}` stores user-specific content/children and boolean `read`. Only that UID can read its inbox/preferences/device records; the client can update only inbox `read`. Admins cannot directly list parents' token strings.
- Branch `notificationEvents/{eventKey}` is the audit/outbox, with `deliveries/{uidHash}` and dry-run `attempts` children. Only scoped branch admins can read the audit; only trusted server code writes it. `notificationDetection` is server-only. `notificationTokenOwners` and `notificationDeadLetters` are server-only root collections.
- Parent audience derives from current synced students and trip attendance stop assignments (including overrides), not client claims' guardian hints. Sending rechecks membership, preferences and Auth scope. Deleted/disabled/re-scoped users do not receive a queued push. Current sibling names are re-rendered before sending.
- SOS goes to admins of the affected branch plus tenant-wide admins. The canonical transport role remains `transport_admin`; **`tenantAdmin: true`** is an optional trusted identity claim for cross-branch SOS and all-branch broadcasts. Only VidyaNexus/trusted provisioning may set it. Keep branch `users` snapshots synchronized for admin discovery. `driver_stale` is admin-only. No parent can invoke SOS/broadcast as an admin.

## Thresholds and events

Tenant-wide defaults may be supplied by trusted provisioning at `tenants/{tenant}/notificationConfig/default`. Branch admins can override a route at `.../branches/{branch}/config/notifications_{routeId}`. Route config writes still require the existing tenant/branch stamp. Allowed threshold values are validated before use:

```json
{
  "approachMinutes": 5,
  "approachRadius": 500,
  "arrivalRadius": 60,
  "exitMargin": 50,
  "delayMinutes": 10,
  "staleMinutes": 3,
  "timeZone": "Asia/Kolkata"
}
```

Approach qualifies on ETA **or** straight-line geofence distance. Two qualifying distinct GPS sequence samples are required; the candidate resets only outside radius + exitMargin AND ETA + one minute. Arrival emits immediately inside arrivalRadius and ensures approaching exists first. Both latch permanently for that trip/stop. Completed/skipped stops and GPS samples older than 60 seconds are ignored. ETA trigger retries with the same GPS sequence cannot increase the candidate count. A delayed detector consumes unseen fresh history points in sequence, so a near-stop sample is not lost simply because the latest position has moved beyond it. Configuration changes never rearm an already emitted crossing.

Trip/stop/type keys include tenant and branch. Boarding events additionally include the attendance command ID; a bulk command produces one event listing its students, while separate attendance facts remain distinct. Route changes include the source trigger event ID; admin broadcasts/SOS include the caller's stable command ID. One delay/stale alert per trip prevents repeated warnings. Automatic delay is predicted arrival minus scheduled local stop time, with overnight rollover, not M3's historical stationary-time estimate. Driver-reported delay text says it is a driver report.

Preference language is `en` or `kn`. Event toggles, muted child IDs and local quiet hours are evaluated on the server at fan-out and again before send. Quiet hours support midnight crossings and IANA time zones; equal start/end means disabled interval. SOS/stale alerts bypass app preferences. A quiet/muted event is suppressed, not deferred until morning. Operator-authored broadcast/SOS text is retained as written; template text is localized, not machine-translated.

## Delivery semantics, retry and audit

Detection commits deterministic domain events and crossing state together. Firestore outbox triggers publish references to Pub/Sub; subscribers resolve guardians and create deterministic per-guardian deliveries/inbox entries, then separate delivery messages send batches of at most 500 device tokens through `sendEachForMulticast`. The position/ETA pipeline never waits for FCM.

Each delivery has a transactional send lease, per-token outcomes, attempts and nextAt. Known per-token transient errors back off 2, 4, 8 and 16 minutes, at most five attempts. Accepted/permanent/ambiguous tokens are never included in an automatic retry. Invalid/unregistered tokens are deleted only if the saved token still equals the failed token, preserving rotations. Permanent/exhausted errors go to `notificationDeadLetters`. Unknown send outcomes, or a worker interrupted for over ten minutes, are quarantined rather than risking a duplicate. Investigate before an explicit manual recovery; never blindly reset all completed deliveries. No exactly-once guarantee can span Firestore and FCM, and push receipt/display remains subject to the OS and network.

Audit `recipientsCount` counts guardians; `deliveredCount` counts devices accepted by FCM (not confirmed delivered); `failedCount`, `tokensPruned`, timestamps/errors record outcomes. Dry-run records hashed-token payloads and `wouldSend`, with **zero** deliveredCount. Token strings are not printed. Set retention/TTL and access policies for inboxes, event logs, token ownership indexes and dead letters; no production retention policy is silently chosen here. The dashboard shows the last 24 hours for the admin's branch.

Broadcasts require preview/confirmation and a stable command ID. A branch admin can target one route or their branch; `all` requires the tenantAdmin claim. One new broadcast per branch per minute is allowed; retries of the same command do not consume a second slot.

## Run the checks and a real-device test

From `functions/`, with Java 21+ available:

```sh
npm ci
npm run lint
npm run build
npm run test:contracts
npm run test:emulators
npm run test:notifications
npm run test:smoke
```

`test:notifications` starts only demo loopback emulators, seeds real membership, registers a fake test token, invokes the assigned-driver GPS simulator and asserts the exact full-trip event/log sequence. All FCM payloads remain dry-run. M3's `npm run replay:gps` continues to work without map/GPS changes.

For one **operator-authorized real push**, write a test-device token to a private local file. Use application-default credentials belonging to the selected Firebase project; never paste a service-account key into source:

```sh
# Shows a redacted would-send payload; does not call FCM.
npm run push:test -- --project YOUR_PROJECT --token-file /secure/test-token.txt
# Explicitly sends one real test notification.
npm run push:test -- --project YOUR_PROJECT --token-file /secure/test-token.txt --send
```

This script has not been run against a real device/project during M4. Use [DEVICE_TEST_PLAN.md](DEVICE_TEST_PLAN.md) for physical checks and [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) for console/signing gates.
