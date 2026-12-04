# M1 local runbook

M1 is local source implementation and verification only. Use the explicit `demo-stopiq` project below. No production export, migration, deployment, claim changes or ERP writes were performed.

## Toolchain

Use Flutter 3.38.8 / Dart 3.10.7, Node 22 (deployment engine), npm and Java 21 for Firebase emulators. This workspace's installed Node 24.13.0 ran the tests and HTTP smoke successfully; Node 22 deployment/runtime validation remains a release check. Functions dependencies are locked in `package-lock.json`. On this Mac, Java 21 is available inside Android Studio:

```sh
export JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home'
export PATH="$JAVA_HOME/bin:$PATH"
```

## Flutter analysis

From `mobile/`:

```sh
flutter pub get
flutter analyze
```

## Flutter tests

From `mobile/`:

```sh
flutter test
```

## Functions build and lint

From `functions/`:

```sh
npm ci
npm run lint
npm run build
```

## Firestore and RTDB rules tests

From `functions/`, with Java configured and emulator ports free:

```sh
npm run test:emulators
npm run test:smoke
```

The first command starts Auth, Firestore, RTDB and Storage, runs 17 test groups, and shuts them down. Expected permission-denied logs are negative assertions, not failures. The second starts Functions too and checks real Auth tokens and callable HTTP requests through start → attendance → end, including anonymous access and claim-escalation rejection. `npm test` alone requires already-running emulators and their environment variables.

`firebase.emulators.json` deliberately uses a **single Firestore rules configuration**. The installed CLI warned that multiple configured databases were unsupported by its emulator loader and otherwise loaded open rules. This configuration applies `firestore.rules`, whose `database == 'transport'` condition denies `(default)` and other database IDs. Tests exercise named `transport` and explicitly verify `(default)` denial. Production `firebase.json` separately maps `transport` to its rules and `(default)` to `firestore.default-deny.rules`; do not substitute the production multi-database file for local tests.

## Start and seed the suite

Terminal 1, from `functions/`:

```sh
npm run serve
```

Terminal 2, from `functions/`:

```sh
export GCLOUD_PROJECT=demo-stopiq
export FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
export FIREBASE_DATABASE_EMULATOR_HOST=127.0.0.1:9000
npm run seed
```

The seed refuses non-loopback or non-demo targets. Start fresh emulators before reseeding; the seed resets fixture buses/access grants but does not purge historical trip subcollections. Fixtures are explicitly synthetic ERP snapshots: tenantA, branchA/branchB, three routes, three buses, three drivers, 40 students and three guardian accounts. No authoritative ERP records are created. Named Firestore `transport` is used throughout; live telemetry is only RTDB.

| Account | Branch | Role |
|---|---|---|
| adminA@demo.stopiq.test | branchA | transport_admin |
| adminB@demo.stopiq.test | branchB | transport_admin |
| driver1@demo.stopiq.test, driver2@demo.stopiq.test | branchA | driver |
| driver3@demo.stopiq.test | branchB | driver |
| parent1@demo.stopiq.test, parent2@demo.stopiq.test | branchA | parent |
| parent3@demo.stopiq.test | branchB | parent |

All fixture accounts use password `Emulator-only-123!`. Use email sign-in. Auth 9099, Functions 5001, Firestore 8080, RTDB 9000, Storage 9199, Emulator UI normally 4000 (the CLI prints its actual address).

Terminal 3, from `mobile/`:

```sh
flutter run --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=EMULATOR_HOST=127.0.0.1
```

Use `EMULATOR_HOST=10.0.2.2` for the Android emulator. Choose a supported configured Flutter target. Physical-device/LAN testing needs emulator host binding and platform network configuration; it was not part of M1. The emulator flag uses explicit demo Firebase options. Outside emulator mode, provide the real `FIREBASE_DATABASE_URL` and validated native Firebase configuration; M1 does not resolve the missing ERP project/platform credentials.

Driver simulation remains available only in emulator mode. Real permission denial never enables simulation. Start a trip, mark a child or stop roster, stop, and start again to see a fresh trip ID and roster. Force an error and retry the active trip command to recover a `starting`/`closing` transition. Transport callbacks are online-only; a durable offline outbox and native background tracking are later milestones.

## Claims and data contracts

VidyaNexus's trusted identity backend must merge `tenantId`, `branchId` and `role` (`transport_admin`, `driver`, `parent`) into existing Auth custom claims. Refresh the client token after changes. StopIQ has no client-accessible role provisioning API: `setRoleAndSchool` always rejects. The retained bootstrap script and seed are emulator-only.

Operational scope: `transport/tenants/{tenantId}/branches/{branchId}`. Students and guardian ACLs are trusted snapshots, read-only to clients. Parent queries include their UID in `guardianUids`; driver roster queries include their `driverId`. Admins cannot edit active vehicle/route assignments or directly alter trip/attendance/access records. Callables derive scope from tokens, validate strict payloads, and transact lifecycle/attendance changes.

RTDB uses `/liveTrips/{tenantId}/{tripId}/{access,position}`. Only the server controls access. A grant authorizes the assigned driver and guardian readers for at most eight hours. Firestore keeps the assignment reserved during `starting`/`closing`; failed cross-store transitions require retry. A closed RTDB tombstone cannot be reopened by a delayed start. Firestore and RTDB are not one atomic database: telemetry authority follows the RTDB grant until revocation succeeds or it expires. Long-running trips need a later renewal/operational policy. Completed trips deny telemetry and attendance writes. Guardian revocation/snapshot synchronization belongs to M2 and is a release prerequisite.

## Default-to-transport migration rehearsal

`functions/scripts/migrate.cjs` accepts a reviewed JSON export, performs validation and defaults to a dry run. It is not a production export utility. Export legacy documents with trusted project tooling and retain a backup first; do not point seed scripts at production. Example input shape:

```json
{
  "schoolId": "legacySchool",
  "tenantId": "tenantA",
  "branchId": "branchA",
  "studentMap": {
    "legacyStudent": {
      "studentId": "erpStudent123",
      "guardianUids": ["verifiedGuardianUid"],
      "driverId": "verifiedDriverUid",
      "routeId": "route1"
    }
  },
  "records": [
    {"path": "schools/legacySchool/students/legacyStudent", "data": {"name": "Reviewed ERP snapshot", "busId": "bus1", "defaultStopId": "stop1"}}
  ]
}
```

Include the related buses, routes and config documents for a complete branch rehearsal. Validate stop, bus, route, driver and guardian mappings against ERP. Stops without legacy IDs receive deterministic IDs; reconcile students' stop references to these IDs before applying. The example illustrates shape, not a complete runnable branch.

From `functions/`:

```sh
npm run build
node scripts/migrate.cjs /path/to/reviewed-export.json
# With the three emulator host variables and GCLOUD_PROJECT from above:
node scripts/migrate.cjs /path/to/reviewed-export.json --apply
```

The script only accepts supported `schools/{sourceSchool}/{buses|routes|students|config}/{id}` records. It rejects active trips, mismatched source scopes, invalid IDs and missing verified student/guardian mappings, strips legacy live coordinates, and derives route/bus guardian lists. Applying is permitted only to the named transport emulator and refuses existing destination documents. Each record is transactional; a whole import is not atomic, so use a fresh emulator for each rehearsal and verify record counts/relationships afterward.

Legacy globally scoped trips/attendance, invitations and profiles require separate reviewed archival/mapping. They are deliberately rejected, not silently assigned to a tenant. Production cutover still requires a verified ERP project/schema, claim provisioning, master synchronization, complete historical mapping, backup/rollback, maintenance window, creation of the named database and deployment of the named/default/RTDB rules. Never deploy default-deny rules over unrelated default-database applications without confirming ownership. No live cutover was authorized or executed here.
