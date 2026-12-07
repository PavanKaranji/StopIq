# B3 current integration: scoped ERP access and client sessions

B1, B2 and B2.1 were accepted by the user. B3 implements ERP transport access administration, derived guardian capabilities, Firebase phone driver exchange and Flutter ERP-session flows. See [B3_REPORT.md](B3_REPORT.md) and VidyaNexus `docs/stopiq/B3_RUNBOOK.md` for files, tests, flags and staging prerequisites. [ERP_CONTRACT.md](ERP_CONTRACT.md) / [OpenAPI](erp.openapi.json) are version 1.1.0-b3. No cloud/Neon/deployment occurred; exchange runtime still refuses non-demo binding. Physical-device behavior and zero-delay cross-service revocation remain unverified/gated.

## Earlier B1 record (historical)

# Current integration: B1 scoped ERP HTTP boundary

Phase A identified the active VidyaNexus Neon/JWT API. The accepted integration is now scoped ERP API + durable outbox + transport-only Firebase identity bridge, with separate apps first. The Data Connect StudentTransport kit is retired under `integrations/vidyanexus/archive/`; installers are disabled.

The authoritative B2 handoff is [ERP_CONTRACT.md](ERP_CONTRACT.md), with [OpenAPI](erp.openapi.json). B1 implements only StopIQ's HTTP gateway, signed receiver, identity verifier and local emulator wiring. No ERP repository, Neon database or cloud project is changed. A new isolated Firebase staging project is required later; local work uses demo-stopiq and synthetic fixtures. Real signer/credential/IAM binding and client renewal remain unverified. B1 completion requires Node 22 verification; see [B1_REPORT.md](B1_REPORT.md).

---

The following M1–M6 integration notes are historical; Data Connect instructions below are superseded and must not be executed.

# StopIQ / VidyaNexus integration — M2

Updated 27 November 2026 (Asia/Kolkata). M2 provides local plumbing, a typed integration seam and a separately mergeable Data Connect patch. VidyaNexus is absent from this workspace; no real project, production migration, ERP write or deployment was performed. Stop after M2.

## Architecture and storage

- ERP students, guardians, branches, classes and academic years remain authoritative in VidyaNexus Data Connect. StopIQ reads through `ErpGateway`. The only proposed ERP write surface is the agreed StudentTransport link.
- All runtime Flutter/Functions Firestore access selects database ID **`transport`**. Operational paths are `tenants/{tenantId}/branches/{branchId}`. The only `(default)` Admin SDK access is the explicitly emulator-guarded legacy migration/rehearsal tooling.
- Positions live at `/liveTrips/{tenantId}/{tripId}/position` with `tenantId`, `branchId`, `tripId`, `lat`, `lng`, `speed` (m/s), `heading` (degrees), `ts` (server milliseconds), `status`, and optional `estimatedDelayMinutes`. Sibling `access` is server-only and contains scoped driver/guardian membership, active status and expiration. Closed tombstones cannot be reopened by a delayed start.
- RTDB writes require the assigned active driver, matching tenant/branch, permitted fields/ranges and a fresh monotonic timestamp. Parents require current grant membership and branch; transport admins may read active trips **within their tenant across branches**, as explicitly requested in M2. Firestore admin CRUD remains branch-scoped. RTDB indexes cover `access/branchId` and `access/status`; root listing remains denied.
- `LiveTripRepository` and `liveTripPositionProvider` are the Flutter boundary; parent/admin streams and driver writes use the repository. `LiveTripReader.readActive` is the validated Functions-side reader used by the ETA trigger. Existing mock/playback GPS is retained; no native background tracking or new map/FCM implementation is included.

Production `firebase.json` maps named `transport` and default-deny rules separately. **Use `firebase.emulators.json` locally**: the installed emulator loader does not reliably load multi-database rule entries. Its single rules file explicitly allows only `database == 'transport'`; tests verify both transport access and default denial. Do not replace this configuration with the multi-database deployment file during testing.

## Flutter package and tenant/auth adapter

`packages/stopiq_transport` owns the existing screens, repositories, theme, models, router and assets. `mobile` is the thin standalone shell. The host supplies Firebase initialization and existing Auth, so mounting does not create or sign into another user system.

```dart
import 'package:stopiq_transport/stopiq_transport.dart';

// Under VidyaNexus's MaterialApp/Navigator, after host Firebase initialization:
TransportModuleScope(
  app: existingFirebaseApp,
  authAdapter: FirebaseTenantAuthAdapter(existingFirebaseAuth),
  preferences: existingPreferences,
  databaseUrl: existingProjectRtdbUrl,
)
```

A host with its own token stream implements `TenantAuthAdapter.watchContext()` and maps verified claims using:

```dart
TenantContext.fromClaims(uid, {
  'tenantId': tenantId,
  'branchId': branchId,
  'role': 'parent', // transport_admin | driver | parent
  'guardianOf': ['erpStudentId'], // optional hint, defaults to []
});
```

Context is immutable; invalid IDs, roles or guardian arrays throw. Preserve unrelated ERP claims when provisioning. Do not let clients provision their own claims. Large guardian lists must respect Firebase token size limits; current snapshot relationships enforce access independently of this optional hint. Refresh tokens after claim updates. A supplied adapter must emit updates and null on sign-out. The module owns an isolated provider container and disposes it when unmounted or its host binding changes.

Parent tracking queries current snapshots by `guardianUids`, selects actual children, and derives bus/current trip from their assignment. A missing assignment is an empty state; an auth/snapshot/telemetry error is an error state. No fixed child, bus, plate, route, driver or speed is used as a parent-data fallback. Real geographic maps and notification UX remain TODO(M3+).

Standalone full app: `mobile/lib/main.dart`. Standalone driver entrypoint: `mobile/lib/main_driver.dart`, which rejects non-driver claims before opening a role screen. Both reuse the package and same Firebase identity. This is an entrypoint, not a separately signed native flavor.

## ERP gateway contract

Implementation: `functions/src/erp/gateway.ts`. Scope is `{tenantId, branchId}` with validated IDs. The four methods are:

| Method / connector operation | Variables | Normalized response |
|---|---|---|
| `getStudentsByBranch` / `StopIQGetStudentsByBranch` | tenantId, branchId, academicYearId, afterStudentId, limit=100 | `{students: [...], studentTransports: [...]}`; gateway joins by studentId and returns `{students, nextCursor}` |
| `getGuardiansForStudent` / `StopIQGetGuardiansForStudent` | tenantId, branchId, studentId | `{guardians: [{uid}]}` → unique current guardian UIDs |
| `getBranch` / `StopIQGetBranch` | tenantId, branchId | `{branch: {tenantId, branchId, name, academicYearId, revision}}` |
| `getClassList` / `StopIQGetClassList` | tenantId, branchId | `{classes: [{tenantId, branchId, classId, name}]}`; complete branch class list |

Each student supplies `studentId, tenantId, branchId, displayName, classId, photoUrl` (nullable), `revision` (nonnegative integer), and `active`. A transport row supplies `studentId, routeId, pickupStopId, dropStopId, academicYearId, status` (`active|inactive`). The typed gateway attaches `transport` or null. Read templates are in `integrations/vidyanexus/erp-query-templates/required-reads.gql.template`. Adapt master names/scalars/aliases to the real schema; do not add duplicate masters to make templates compile.

Paging must be ordered by studentId, use `afterStudentId` exclusively, return at most 100 rows, and include inactive students. Empty complete results are meaningful deletions; failed or incomplete reads must throw. Repeated/nonadvancing cursors and duplicate/cross-scope records are rejected. `getClassList` and guardian results must be complete, including any host pagination. Branch revision must change with relevant committed source changes so the before/after watermark can detect a read spanning an ERP update. Implement it using the host's existing version/outbox mechanism; no unrelated schema alterations are supplied here.

`EmulatorErpGateway` reads privileged synthetic `_erpFixtures/{tenantId}_{branchId}` documents in the transport emulator and requires `demo-stopiq` plus a loopback Firestore endpoint. These documents are not accessible to clients. Seed data is read through the **same sync service** that builds operational snapshots.

`DataConnectErpGateway` is the host binding/stub: it fails closed when no executor is configured. Its typed mapping is implemented and tested with an injected executor. Production only enables the named Admin SDK query executor when all of these are configured after the patch has been merged and validated:

```text
STOPIQ_ERP_CONNECTOR_READY=true
STOPIQ_ERP_SERVICE=<existing VidyaNexus service ID>
STOPIQ_ERP_LOCATION=<existing service location>
STOPIQ_ERP_CONNECTOR=<connector containing the four server-only read operations>
```

There is no production fixture fallback and no master mutation method. Admin SDK named queries execute with service-account privileges, so restrict IAM and expose only these read operations through the gateway. The read templates use `@auth(level: NO_ACCESS)` to prevent direct client invocation. The public StudentTransport connector has its own canonical role and token-scope guards. Firebase documents [custom-claim authorization expressions](https://firebase.google.com/docs/data-connect/authorization-and-security) and [Admin SDK named query execution](https://firebase.google.com/docs/reference/admin/node/firebase-admin.data-connect.dataconnect).

## StudentTransport patch and what to do in VidyaNexus

Merge [the separate patch folder](../integrations/vidyanexus/README.md). It defines only `StudentTransport(studentId, tenantId, branchId, routeId, pickupStopId, dropStopId, academicYearId, status)` with a composite scope/student/year key and role-guarded list/get/upsert operations. Parent and driver mutation access is denied; tenant/branch are server expressions from claims, not mutation variables. Before exposing assignment mutations, add the host's real student/branch/year relationship checks; scalar references in the portable patch do not invent foreign keys to absent ERP tables.

Required host work: map/compile the read templates, validate role/scope and reference checks on its Data Connect emulator, generate/review the additive SQL diff, provision canonical claims, bind the connector, restrict publisher/IAM access, and emit change events after committed ERP updates. Do not turn the ready flag on until staging contract tests pass. Local GraphQL parser/contract checks do **not** establish compilation or authorization against the absent ERP schema.

## Sync, change events and nightly reconciliation

`onErpTransportChange` consumes the IAM-protected Pub/Sub topic `vidyanexus-erp-changes`. The trusted ERP backend publishes after its transaction/outbox commits; clients must have no publisher permission. PostgreSQL/Data Connect changes do not automatically create this event.

```json
{
  "eventId": "stable-outbox-event-id",
  "tenantId": "tenantA",
  "branchId": "branchA",
  "entity": "studentTransport",
  "studentId": "erp_student_1_1"
}
```

`entity` is `student|guardian|branch|class|studentTransport`; studentId is optional for branch-wide changes. Event payloads identify the scope only: snapshots are fetched from ERP, never accepted from Pub/Sub as authoritative student data. A delayed/replayed event therefore reads current source state. Register allowed scopes server-side in transport:

```text
erpSyncScopes/tenantA_branchA
{tenantId: "tenantA", branchId: "branchA", enabled: true}
```

`reconcileErpNightly` runs at **02:00 Asia/Kolkata** over enabled registered scopes, with scheduled retries. It calls the same service as the change handler. Local tests invoke the scheduled handler; `npm run reconcile` provides an emulator-only manual equivalent. The cron schedule itself is not emulated or deployed in this milestone.

The service validates complete source pages, scope, classes and existing route/bus/stop links before writing. Snapshots include the requested `studentId, displayName, class, branchId, guardianUids, stopId, routeId, photoUrl`, plus tenant, academic year, pickup/drop IDs, bus/driver assignment, source revision/hash and legacy `name/defaultStopId` aliases used by existing screens. There are no new authoritative students. Inactive/unlinked/missing students lose memberships; missing students become tombstones after a complete, stable source read.

A per-branch lease serializes syncs. Trip starts read that lease transactionally and retry while refresh is in progress. Content hashes suppress unchanged snapshot writes/timestamps. Bus/route ACLs and child-bearing historical/active trip records are refreshed; changed live grants are revoked before the refresh and restored only with current guardians. An unchanged sync does not churn RTDB membership. Closed grants stay closed. Already downloaded client data cannot be erased by revoking future server reads.

Firestore and RTDB are not one atomic database. Interrupted sync may leave partial snapshot/ACL progress or live readers denied; retry the same event to converge. Lease ownership is rechecked on writes, and failures release the lease. Source failure/inconsistent revision occurs before deletion. This branch-oriented implementation is tested on 40 students; production should load-test large histories, function timeouts and throughput before rollout. High-volume queue partitioning is not claimed by these tests.

Logs use `erp_sync_started`, `erp_sync_completed`, `erp_sync_failed`, `erp_sync_invalid_event` and `erp_sync_unregistered_scope`. Valid-event failures write `erpSyncFailures/{hash(scope,eventId)}` with scope, event ID, status, reason, attempts and time; the handler throws for retry. Successful replay marks an existing dead letter resolved. Malformed/unregistered envelopes are quarantined without snapshot writes and require operator review/replay after correcting the source/registration. Do not grant app clients access to fixture, lease, scope or failure collections. Monitor pending/quarantined failures and expired leases before a production launch.

## Default-to-transport migration and rollback

`functions/scripts/migrate-database.cjs` reads the **default emulator database directly**, transforms reviewed legacy school mappings and writes only the named transport emulator. All modes require loopback Auth/Firestore/RTDB endpoints and the demo project. Production execution is intentionally unavailable.

The manifest is `{branches: [{schoolId, tenantId, branchId, studentMap}]}`. `studentMap` is keyed by legacy student ID and contains verified ERP studentId, guardianUids, driverId and routeId. The retained `migrate.cjs` is the earlier JSON-export transformer; use `migrate-database.cjs` for M2 idempotent database migration.

Dry-run scans all supported collections and reports `source/create/unchanged/conflict` counts per collection. Identical destinations are skipped, conflicting destinations are rejected before applying, and per-record transactions handle races. A deterministic run ID and `_migrations/{runId}/records` journal record only newly created destinations. Retrying after partial application skips completed records. The source database is never edited by migration.

Supported legacy mappings: `schools/{schoolId}/{buses|routes|students|config}/{id}`. Active trips, unknown nested collections, ambiguous legacy global attendance/history and missing ERP identity mappings need separate reviewed archival/mapping; do not silently assign them to tenants. This rehearsal is a migration path for the seeded contract, not a claim that unknown real historical data can be automatically inferred. No production cutover occurred.

Rollback removes only journal-owned destinations whose current hash still matches the migrated value. Edited records are retained and reported as conflicts; unrelated/preexisting equal destinations are never journal-owned. A whole migration/rollback is not atomic. Keep the source/export backup and a maintenance window for any future production cutover, review history mappings, provision the named database/rules, and verify ownership before applying default-deny rules.

Rehearsed result: **48 records** = 3 buses + 3 routes + 40 students + 2 config. Dry-run created nothing; first apply copied 48; second apply created zero and reported 48 unchanged. A deliberate bus edit was preserved by rollback (47 removed, 1 conflict). Evidence: [M2 migration rehearsal](M2_MIGRATION_REHEARSAL.json).

## Local run commands

Use Flutter 3.38.8/Dart 3.10.7, the checked-in lockfiles, Node 22 deployment target and Java 21. Local verification used installed Node 24.13.0; validate Node 22 in the host release environment. On this Mac:

```sh
export JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home'
export PATH="$JAVA_HOME/bin:$PATH"
```

From `functions/`:

```sh
npm ci
npm run build
npm run lint
npm run test:contracts
npm run test:emulators
npm run test:smoke
```

Run the two emulator suites sequentially; they use the same ports. `test:smoke` covers real emulator Auth/callable HTTP and actual Pub/Sub delivery through Functions into snapshot sync. It does not call Data Connect production. Pub/Sub uses port 8085; existing Auth/Functions/Firestore/RTDB/Storage ports remain 9099/5001/8080/9000/9199.

For interactive use, terminal 1 from `functions/`: `npm run serve`. Terminal 2 from `functions/`:

```sh
export GCLOUD_PROJECT=demo-stopiq
export FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
export FIREBASE_DATABASE_EMULATOR_HOST=127.0.0.1:9000
npm run seed
npm run reconcile
npm run seed:legacy -- /tmp/stopiq-migration-manifest.json
npm run migrate:emulator -- /tmp/stopiq-migration-manifest.json
npm run migrate:emulator -- /tmp/stopiq-migration-manifest.json --apply
# Repeat to verify unchanged counts. Use the emitted runId to roll back:
npm run migrate:emulator -- --rollback <runId>
```

Use fresh emulators before seeding/rehearsal; seed resets fixture assignments/live grants and is not an operational reset of historical trip records. `seed:legacy` deliberately copies synthetic fixture source into the default emulator and maps its destination to `migrationTenant`, keeping the regular seeded tenant available for app testing.

Dataset: 1 operational tenant (`tenantA`), 2 branches, 3 routes/buses/drivers, 40 students, guardian links and class fixtures. Accounts: `adminA`, `adminB`, `driver1`–`driver3`, `parent1`–`parent3` at `@demo.stopiq.test`; password `Emulator-only-123!`. BranchA has drivers/parents 1–2, branchB has 3. Seed emits canonical claims and guardian hints; operational snapshots come from gateway reconciliation.

### Flutter package analysis and tests

From `packages/stopiq_transport/`:

```sh
flutter pub get
flutter analyze
flutter test
```

### Standalone Flutter analysis and tests

From `mobile/`:

```sh
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=EMULATOR_HOST=127.0.0.1
# Driver entrypoint:
flutter run -t lib/main_driver.dart --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=EMULATOR_HOST=127.0.0.1
```

For Android emulator use `EMULATOR_HOST=10.0.2.2`. Keep existing mock simulation opt-in for emulator testing. Real maps, native background GPS and FCM are deferred; platform release/Firebase credentials and physical-device verification remain prerequisites. The preexisting web Auth override is retained in the standalone app and must be reviewed with the host's package resolution before a web release.

## M3 host wiring

The host keeps the same `TransportModuleScope` / claims contract. Configure Maps SDK keys and native location capabilities in the host Android/iOS shells as documented in RUNBOOK.md; package extraction cannot add these permissions to a different host's manifest automatically. Supply the same RTDB URL to the mounted module and `STOPIQ_DATABASE_URL` to Functions. Shared `TransportMap`, `RouteEditor` and tracking guidance are exported by the package. Drivers need a native Android/iOS shell for continuous background tracking; web hosts can render parent maps after loading their restricted Google Maps JavaScript SDK.

Deploy the new `advanceStop` callable and position-triggered ETA function with existing lifecycle guards. RTDB rules now include immutable ordered `points`, server-only `metrics`, and parent-readable active-trip `eta`. Old Firestore ETA/geofence records are historical only; the parent consumes RTDB ETA. No additional ERP tables or connector operations are introduced by M3. See DEVICE_TEST_PLAN.md before enabling background tracking for real families.


## M4 host notification integration

Mount `TransportModuleScope` under the host's MaterialApp/Navigator. Provide `onNotificationNavigate` to route notification taps through the host go_router, and register the module inbox/settings, `/parent/trips/:tripId?child=...`, `/admin/notifications/:eventKey` and broadcast routes (the standalone router contains the reference builders). The module starts its notification lifecycle on authenticated profile availability and refreshes on resume. Firebase Messaging uses the host default Firebase app; do not mount a transport instance from a different Firebase project under a default Messaging app.

Before the host signs out, call the module container's `notificationClientProvider.beforeLogout()` and await completion, then sign out Auth. This is necessary to unregister while credentials are still valid. The standalone AuthRepository already does this. Supply the default native Firebase/APNs configuration, icon/channels/entitlements and the iOS `stopiq/notifications` clearBadge platform method (see AppDelegate). Exported notification providers/screens support overrides for host routing and tests. Do not add a second background-message handler or display a second notification for the same APNs alert.

VidyaNexus continues to own roles and student/guardian membership. Keep branch user/admin snapshots in sync. Optional trusted `tenantAdmin: true` authorizes all-branch broadcasts and tenant-wide SOS reception; regular admin client reads stay branch-scoped. Integration contracts are in [NOTIFICATIONS.md](NOTIFICATIONS.md). Earlier M2 mock/deferred statements in this document describe that accepted historical milestone, not current runtime behavior.

## M5 operations extension (30 November 2026)

Merge [m5-operations](../integrations/vidyanexus/m5-operations/README.md) into the host connector after the M2 schema/read contract. It adds `StopIQGetStaff` and `StopIQAssignStudentTransportBatch` only. Map the staff read fields, compile the guarded server-only operations, test atomic link upserts/cross-scope denial/retries, and enable STOPIQ_ERP_OPERATIONS_READY only after verification. No master ERP table is modified. The emulator gateway writes only fixture StudentTransport links and immediately exercises normal snapshot reconciliation.

Deactivation strips only StopIQ claims, revokes refresh tokens, removes FCM registrations, denies cached transport JWTs and finalizes active trips. Do not re-grant transport claims to an inactive driver without the explicit onboarding/reactivation workflow. Host identity refresh must honor the transport access markers and privacy suppression records. Privacy export/anonymisation is a verified admin hook; complete corresponding source ERP/shared Auth and backup handling in the host. See [OPERATIONS.md](OPERATIONS.md) for the data inventory, preserved audit/opaque IDs, report Storage IAM and failure recovery.

Production connector compilation, real staff account mapping, Data Connect transactional behavior and IAM signing remain unverified because the VidyaNexus repository/project is outside this workspace. M5 does not authorize cutover or deployment.

## M6 cutover kit

The current authoritative host merge instructions are [MERGE_GUIDE.md](../integrations/vidyanexus/MERGE_GUIDE.md). M6 adds a dry-run local installer, relationship checks, reusable `verifyErpContract`, a synthetic-staging contract runner and namespaced claim extension that preserves existing ERP roles. Earlier flat-claim examples remain legacy compatibility examples, not the recommended host grant format. Direct client StudentTransport mutations are now server-only; use the guarded gateway after atomic host relationship validation. [CUTOVER.md](CUTOVER.md) covers history mapping and emulator-tested rollback; [GO_NO_GO.md](GO_NO_GO.md) preserves all unverified host gates.
