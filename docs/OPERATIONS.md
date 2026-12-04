# M5 operations runbook

M5 adds real admin workflows to the shared Flutter package. It does not deploy Firebase, migrate production data or cut over VidyaNexus. Operational records use Firestore **transport**; live telemetry remains RTDB. ERP master records remain read-only. Only the additive StudentTransport link is written through the ERP gateway.

## Start locally

Use Node 22, Java 21+, Flutter and the dependencies installed from the lockfiles. From the repository:

```sh
cd functions
npm ci
npm run build
npm run serve
```

In another terminal, from `functions/`:

```sh
GCLOUD_PROJECT=demo-stopiq \
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
FIREBASE_DATABASE_EMULATOR_HOST=127.0.0.1:9000 \
FIREBASE_STORAGE_EMULATOR_HOST=127.0.0.1:9199 \
METADATA_SERVER_DETECTION=none npm run seed
```

The seed refuses non-loopback services and any project other than demo-stopiq. `npm run seed:base` preserves the smaller M1–M4 fixture. Full seeding creates 41 students (40 assigned and one unassigned), 3 routes/drivers, 2 branches, 90 completed trips over 30 days, one older retention example, expiring/expired vehicle documents, a deliberately overcapacity bus and a stale active bus with an SOS incident. History is generated data in the emulator, never a fallback in application screens. A repeated seed restores demo records; use a fresh emulator for deterministic tests. The active stale bus is in branchB; branchA is available for assignment demos.

Accounts: `adminA`, `adminB`, `driver1`–`driver3`, `parent1`–`parent3`, each with email `<uid>@demo.stopiq.test` and password `Emulator-only-123!`. BranchA has adminA/drivers1–2/parents1–2; branchB has adminB/driver3/parent3.

```sh
cd mobile
flutter pub get
flutter run --dart-define=USE_FIREBASE_EMULATORS=true
# Android emulator: also --dart-define=EMULATOR_HOST=10.0.2.2
```

Use a restricted Maps key as described in RUNBOOK.md. For admin web, set a separate HTTP-referrer restricted Maps JavaScript key in the shell and run `python3 tool/build_web.py --dart-define=USE_FIREBASE_EMULATORS=true` from mobile/. Serve `mobile/build/web` over localhost. The script injects the key into generated output only. For a production web build, provide public Firebase web configuration using an ignored `--dart-define-from-file` containing FIREBASE_API_KEY, FIREBASE_APP_ID, FIREBASE_MESSAGING_SENDER_ID, FIREBASE_PROJECT_ID, FIREBASE_AUTH_DOMAIN, FIREBASE_STORAGE_BUCKET and FIREBASE_DATABASE_URL. Register the web origin in Firebase Auth. This configuration is preparation, not authorization to deploy.

## Admin workflows

- **Vehicles:** registration, capacity, make/model, three expiry dates and PDF/JPEG/PNG documents (10 MiB maximum). Files are scoped by tenant/branch/vehicle. Reads require an admin; the app obtains a 15-minute signed download link. Vehicle edits are blocked during an active trip. Capacity cannot be reduced below assignments.
- **Drivers:** choose a paginated ERP staff record or provide a phone in E.164 format; an existing scoped UID is also supported. Phone onboarding provisions Auth/claims, and the driver signs in with the existing OTP flow. No unsolicited SMS invitation is sent. Licence/expiry, active state and assigned vehicle/route are shown. Route editing controls assignment. Deactivation denies cached JWTs with trusted Firestore/RTDB access markers before stripping transport claims, revoking refresh tokens and deleting device registrations. Active trips are finalized through the existing history finalizer. Unrelated ERP claims survive. Repeating deactivation is safe.
- **Routes:** create/edit/clone with an available vehicle and active driver, AM/PM departure times and per-stop schedules. Long-press the map to add a stop, drag markers, edit names/times and reorder stops. AM and PM must contain the same unique stop IDs; order and scheduled times may differ. PM path direction reverses the saved AM geometry. A clone needs its own available vehicle/driver. Removing an assigned stop, overcapacity and active-vehicle changes are rejected.
- **Students:** prefix search, ERP class filter, unassigned filter, paginated selection and bulk pickup/drop assignment. Preview distinguishes missing students/stops, conflicting route links and capacity conflicts. Explicit move confirmation permits replacement of a previous route link. Complete active branch trips before changing assignments. Stable command IDs and a durable branch lock serialize validation, ERP writes and snapshot reconciliation; startTrip refuses an unfinished assignment/route/privacy operation. Retry the original operation after a transient failure. Do not delete a lock without verifying ERP and snapshot state. Source suppression prevents privacy-erased students being assigned or resurrected.
- **Fleet:** at most 50 active trips per page; poll every 10 seconds. Each row reads only RTDB position/ETA, never the full breadcrumb tree. Map markers distinguish normal, stale/late and SOS, with text in the marker details. Tap for roster and trip detail. A branch filter is the authenticated branch; a tenant admin does not gain cross-branch access through these callables.
- **History:** date/route/driver filters, ordered path replay, stop/boarding timeline and notification acceptance/failure counts. Replay is admin-only and caps raw points at the most recent 10,000; after compaction it uses the saved simplified path. Parent history contains only that child's attendance and summary, never historical GPS. Date filters on the trip browser use UTC boundaries; report dates use the branch time zone.
- **Incidents:** SOS creates an open incident. Acknowledge/resolve with a required note. Notes are append-only server records with actor/time; repeat command IDs do not duplicate notes. A resolved incident cannot be reopened. Recorded-route review and stop-change approvals remain accessible.

## Reports, reminders and scheduled jobs

Seven server-generated reports: attendance, child history, stop punctuality, trip distance/duration, driver/vehicle utilisation, late departures and notification delivery. All are branch/role gated, support up to 32 calendar days, and export CSV or PDF to Storage with 15-minute signed links. Kannada/English export headers are translated; Noto Sans Kannada is bundled with its OFL licence. CSV cells are quoted and spreadsheet formula prefixes are neutralized. FCM “accepted” is not proof of device delivery.

Trip completion and notification updates maintain `reportFacts`; the nightly 03:15 Asia/Kolkata job refreshes recent trips and yesterday's `reportDays` aggregate for each enabled ERP scope. Month reports read precomputed facts, rather than scanning attendance subcollections. At most 5,000 matching trips are accepted per report; narrow the range beyond that. Summary distance/duration preserve M3 calculations. Punctuality compares recorded arrival/skip time with the stop schedule; missing actuals remain null. Late departure compares start against the AM/PM departure, in the configured branch time zone. CSV/PDF values retain ISO timestamps and immutable identifiers.

The same nightly job emits deterministic admin-only document_expiring events exactly 30 and 7 calendar days before insurance, fitness, permit and licence expiry, through the existing M4 outbox. Set branch `timeZone` correctly. Notifications remain dry-run unless separately configured under the M4 runbook.

## Retention and privacy

Office & retention settings default to **90 days** of raw GPS and **dry-run enabled**. Preview the eligible count, then switch dry-run off when the configured policy is approved. Only completed trips older than the cutoff qualify. Save a Douglas–Peucker simplified path first, then remove raw RTDB points, position, ETA and metrics; finally mark the Firestore trip compacted. A retry after either write preserves the saved geometry. Active traces are never compacted. Trip summaries, attendance, notification audit and simplified geometry are retained; this job does not automatically expire them. Configure their separate institutional retention period before production.

Privacy hooks support verified admin requests; they are not a claim that the whole institution meets every DPDP obligation. The source ERP and shared Firebase identity remain host-owned.

Stored data includes student ID, display name, class, photo URL, route/stops, guardian UIDs, attendance/times; guardian profile/contact metadata, preferences, device tokens/platform/version/locale and inbox; driver profile/licence/contact; bus and trip coordinates/history; notification recipients/payload/counts/errors; and administrator actions. `transportPrivacyRequest(action: export)` exports the scoped student's snapshot/attendance/summary and linked guardian profile/device/preferences/inbox data to an expiring JSON link. Review that the request is verified and appropriately scoped before handing out that capability.

Anonymisation has a preview and explicit confirmation. It blocks new branch trips while processing and refuses an affected active trip. It removes identifying student fields/photos/guardian links, replaces names with a deterministic pseudonym, redacts related notification bodies/attempts and stop-override details, recalculates membership/report facts, and invalidates cached report files. A server-only suppression tombstone prevents subsequent ERP sync resurrection. Operational IDs, pseudonyms, times, incident notes and administrative audit remain for operational accountability; this is pseudonymisation, not irreversible mathematical anonymisation. Do not place extra personal information in incident free text; review notes/audit and external exports/backups as part of the request.

Optional guardian removal also immediately denies cached transport tokens, removes transport profile/devices/preferences/inbox and strips transport claims. First process their other linked students without requesting guardian deletion; the final child request can include guardianUid. It intentionally does not delete the shared Firebase Auth account or modify ERP master records. Arrange the corresponding ERP identity/master-data, backup and already-downloaded export handling in VidyaNexus. Reuse requestId on retries. Do not remove suppression/access tombstones when reseeding production or reprovisioning claims.

Reference: [Digital Personal Data Protection Act source](https://www.meity.gov.in/static/uploads/2024/02/Digital-Personal-Data-Protection-Act-2023-1.pdf). Institution-specific verification, retention and request handling remain host responsibilities.

## Indexes and configuration

`firestore.indexes.json` adds trip route/driver/status+startedAt combinations, completed-trip retention, guardian history with a document-ID tie breaker, student class/route/name combinations, student event timeline, incident trip/status and approved overrides by date. Large route/trace/attendance arrays are exempted from indexing. The emulator does not verify composite-index deployment; validate the supplied definitions in staging before rollout.

Set STOPIQ_STORAGE_BUCKET to the correct bucket; the Functions service account needs object create/read/delete for report/document storage and permission to sign as itself (`iam.serviceAccounts.signBlob`, commonly Service Account Token Creator on that account). Keep bucket access private. Scheduler/Eventarc/PubSub and named-database permissions follow the existing runbooks. Production V4 signing and IAM must be tested in staging. Emulator links use a local-only HMAC endpoint guarded by the demo project and Storage-emulator environment; they do not exercise IAM signing.

Set STOPIQ_ERP_OPERATIONS_READY=true only after the host M5 connector is compiled and tested, alongside the existing M2 connector configuration. See INTEGRATION.md. Configure officePhone, driverContactMode (masked by default; direct or call_through available), callThroughPhone, timeZone and retention policy. A call-through number must be provisioned by the institution's telephony provider; this code does not provision a proxy phone service.

## Checks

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
METADATA_SERVER_DETECTION=none npm run test:emulators
METADATA_SERVER_DETECTION=none npm run test:operations
```

Tests run sequentially because suites share emulator fixture namespaces. `METADATA_SERVER_DETECTION=none` avoids cloud metadata discovery during local tests; do not export it to production. See DEVICE_TEST_PLAN.md for the physical-device, keyboard/screen-reader and real-key Maps checks not covered by compilation/widget tests.
