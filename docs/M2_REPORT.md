# M2 — Real data plumbing and VidyaNexus integration

Completed locally on 27 November 2026. M1 was accepted; only M2 was executed. No production database, Auth account, ERP schema or deployment was changed. The workspace still has no Git metadata, so no commit was created.

## Delivered

| M2 requirement | Result |
|---|---|
| Named Firestore `transport` | Verified every runtime Flutter and Functions boundary selects `transport`; default database is denied to clients. Existing named rules/indexes retained; separate safe emulator config retained. Only guarded migration/rehearsal tooling accesses `(default)`. |
| Idempotent default-to-named migration | Direct emulator database reader, validated school/ERP mapping, dry-run, per-collection create/unchanged/conflict counts, deterministic run journal, concurrent destination conflict checks and hash-protected rollback. Unknown root/nested collections and active trips fail explicitly. |
| RTDB plumbing | Typed Flutter `LiveTripRepository` plus Riverpod provider; parent/admin streams and driver writer use it. Functions-side `LiveTripReader` validates current active telemetry and is used by ETA. Rules retain assigned active driver and own-child access; M2 explicitly allows tenant-wide admin telemetry reads. |
| Remove parent sample data | Actual child snapshots and selection drive bus/current trip/route/telemetry. Loading, empty and errors remain distinct. Sample child/bus/plate/route/driver/speed fallbacks removed. |
| Tenant/auth adapter and package | Existing feature extracted to `packages/stopiq_transport`, including assets and UI. Public `TenantContext(uid,tenantId,branchId,role,guardianOf)` and Firebase/host adapter; isolated mounted provider container; thin standalone app and driver entrypoint. Existing Riverpod/go_router retained. |
| StudentTransport patch | Separate additive schema + role/scoped connector folder, exact read-operation mapping templates and host migration/rollback notes. No unrelated ERP table definitions/mutations. |
| ERP gateway and sync | Typed four-method interface; guarded fixture implementation; fail-closed Data Connect stub/binding with named-query executor opt-in; Pub/Sub changes and nightly reconciliation; stable source paging/revision checks, leases, hash idempotency, guardian ACL refresh, tombstones, structured logs and dead letters. |
| Seed and deferred scope | Seed now builds 40 operational snapshots through gateway synchronization, with 1 tenant, 2 branches, 3 routes/buses/drivers and linked guardians/classes. Pub/Sub emulator added. Real maps, native background GPS and FCM remain TODO(M3+). |

## Migration rehearsal

The source was seeded into the **default emulator database** and migrated into named `transport` under a separate `migrationTenant` scope. No real export or production data was used.

| Collection | Source | First apply created | Second apply created | Second apply unchanged |
|---|---:|---:|---:|---:|
| buses | 3 | 3 | 0 | 3 |
| routes | 3 | 3 | 0 | 3 |
| students | 40 | 40 | 0 | 40 |
| config | 2 | 2 | 0 | 2 |
| **Total** | **48** | **48** | **0** | **48** |

Dry-run created no destinations. A changed target caused conflict rejection. Rollback removed 47 journal-owned unchanged documents and preserved one intentionally edited bus. Full machine-readable output: [M2_MIGRATION_REHEARSAL.json](M2_MIGRATION_REHEARSAL.json). Legacy globally unscoped history cannot be assigned to tenants without an explicit mapping; the tool refuses unmapped collections instead of guessing.

## Flutter analysis

`flutter analyze` passes with **no issues** in both `mobile/` and `packages/stopiq_transport/`.

## Flutter tests

- Standalone `flutter test`: **14 pass**, preserving all M1 lifecycle, permission, recovery, attendance batching and role-routing regressions. Package asset assertions updated for extraction.
- Package `flutter test`: **6 new tests pass**: canonical claims/guardian hint parsing, host token scope changes and sign-out, parent snapshot/selection/bus resolution with loading/empty/error states, invalid claims surfaced, typed RTDB position decoding, and driver-only entrypoint rejection of parent claims.

No physical-device background GPS, release signing or host-mounted device journey is claimed by these unit/widget tests.

## Functions build and lint

`npm run build` and `npm run lint`: **pass**. Node deployment target remains 22; local verification used installed Node 24.13.0 and Java 21. The GraphQL parser was added as a development dependency for handoff contract validation.

## Named Firestore / RTDB / sync tests

`npm run test:emulators`: **26 groups pass** — the 17 M1 groups plus 9 M2 groups:

1. Data Connect gateway fail-closed behavior and exact operation mapping.
2. Sync idempotency, stable timestamps and client denial of fixture/scope collections.
3. ERP event handling, current-source reads, duplicate replay and nightly reconciliation.
4. Guardian changes revoke snapshot/attendance/live-trip reads and grant current guardians.
5. Source failure dead letters, safe replay, no accidental deletion, and leases blocking racing trip starts.
6. Complete-source deletion creates a membership-free tombstone; restored source reconciles correctly.
7. Tenant-admin RTDB reads, branch-parent restrictions, cross-tenant denial, expiry and Functions reader behavior.
8. Default-to-transport migration dry-run/counts/rerun/conflict/rollback rehearsal.
9. Malformed JSON and unregistered ERP envelopes quarantined without snapshot writes.

Expected permission-denied/error logs are negative assertions. Existing tests continue exercising named/default database isolation, assigned active driver writes, forged payloads, concurrency, attendance and stopped trips. Revocation tests use a fresh client for server-read denial because previously downloaded SDK cache data cannot be retroactively erased.

## Callable and Pub/Sub smoke

`npm run test:smoke`: **pass**. Real emulator Auth sign-in and callable HTTP start/attendance/end pass; anonymous start and client role provisioning fail. A message published through the actual Pub/Sub emulator reaches the Functions handler, reads the fixture ERP gateway and updates the student snapshot. The immutable attendance mock trigger also executes. No real FCM or Data Connect service is contacted.

## Data Connect handoff checks

`npm run test:contracts`: **pass**. GraphQL syntax parses; the additive table has exactly the eight requested fields; public operations require scoped admin claims and derive tenant/branch server-side; the four required ERP templates are read-only and have the expected operation names.

This is **not** compilation or authorization execution against VidyaNexus's absent schema. Host table names, ID scalars, foreign-reference checks, query aliases, revision semantics and IAM must be verified in that repository before deployment.

## What you must do in VidyaNexus

1. Merge the [additive patch folder](../integrations/vidyanexus/README.md) into the existing Data Connect service. Keep the shared Firebase project/Auth.
2. Map the four read templates to real master tables/fields and add the host's student/branch/year relationship checks before exposing transport-link assignment mutations. Compile and test admin/parent/driver/cross-scope authorization there.
3. Review/apply only the additive StudentTransport SQL diff in staging; provision canonical claims while preserving existing claims.
4. Configure the gateway's service/location/connector and ready flag only after response contracts pass. Register approved transport scopes and restrict service-account/publisher IAM.
5. Publish committed ERP changes through the documented Pub/Sub/outbox contract, including guardian/deletion/assignment changes; provide a stable branch revision watermark and verify nightly reconciliation.
6. Mount the package using the host FirebaseApp/Auth adapter and existing Navigator, or retain the standalone driver entrypoint. Test platform configuration and package compatibility in the host.

Exact contracts, code example and commands are in [INTEGRATION.md](INTEGRATION.md).

## Remaining P0 items

- **Real ERP binding/deployment:** the host schema and project are not here. Actual Data Connect compilation, relationship checks, change publisher, revision source, IAM, canonical claim provisioning and staging validation remain required. Production mode has no fixture fallback.
- **Production migration/cutover:** approve complete real scope/identity/history mappings, backup/rollback and database/rules provisioning. The M2 migration intentionally runs only against emulators; no live cutover occurred.
- **Production scale and recovery verification:** load-test large branch/history reconciliation and function timeouts, monitor pending dead letters/leases, verify guardian revocation and recovery during source/network outages. Cross-store synchronization converges through retry; it is not an atomic transaction spanning Firestore/RTDB/ERP.
- **M3+ transport readiness:** real maps/recording, native background GPS and permission/release configuration, FCM/APNs/device tokens and delivery, physical-device testing and complete parent trip/history UX remain deferred.

## How to run

See [INTEGRATION.md](INTEGRATION.md#local-run-commands) for Java/toolchain setup, seed accounts, complete emulator startup/reconciliation/migration/rollback commands, host mounting and both Flutter entrypoints. Start with `npm ci`, build/lint/contracts, emulator tests and smoke in `functions/`; analyze/test both Flutter directories. Work stops at M2.

## Files changed

The package extraction moves the existing feature rather than maintaining duplicate implementations:

- `mobile/lib/core/**`, `mobile/lib/features/**`, `mobile/lib/app.dart` → `packages/stopiq_transport/lib/src/` (imports/assets updated).
- New package public API, pubspec/lockfile, analysis config, README, packaged assets, tenant/auth mounting adapter, RTDB repository and parent repository.
- `mobile/lib/main.dart`, new `mobile/lib/main_driver.dart`, `mobile/pubspec.yaml`, `mobile/pubspec.lock`, `mobile/README.md`, and both existing test imports/asset assertions.
- `functions/src/erp/{gateway,sync,triggers}.ts`, new `functions/src/live_trip.ts`; `functions/src/index.ts` and `functions/src/transport.ts` wired to reader/sync exports, sync lease and pickup/drop snapshot stops.
- New `functions/scripts/{migrate-database,seed-legacy-migration,reconcile,check-dataconnect}.cjs`; updated seed and HTTP/Pub/Sub smoke scripts; retained earlier JSON transformer.
- `functions/test/transport.test.cjs`, Functions package/lockfile, `database.rules.json`, `firebase.json`, `firebase.emulators.json`.
- `integrations/vidyanexus/**`, `docs/INTEGRATION.md`, `docs/DECISIONS.md`, `docs/STOPIQ_STATUS.md`, this report and migration evidence JSON.

The detailed path inventory follows. Generated dependency caches, test/build output and generated Functions JavaScript are excluded.

```text
database.rules.json
docs/DECISIONS.md
docs/INTEGRATION.md
docs/M2_MIGRATION_REHEARSAL.json
docs/M2_REPORT.md
docs/STOPIQ_STATUS.md
firebase.emulators.json
firebase.json
functions/package-lock.json
functions/package.json
functions/scripts/check-dataconnect.cjs
functions/scripts/migrate-database.cjs
functions/scripts/reconcile.cjs
functions/scripts/seed-legacy-migration.cjs
functions/scripts/seed.cjs
functions/scripts/smoke.cjs
functions/src/erp/gateway.ts
functions/src/erp/sync.ts
functions/src/erp/triggers.ts
functions/src/index.ts
functions/src/live_trip.ts
functions/src/transport.ts
functions/test/transport.test.cjs
integrations/vidyanexus/README.md
integrations/vidyanexus/dataconnect/schema/student_transport.gql
integrations/vidyanexus/dataconnect/transport-connector/connector.yaml
integrations/vidyanexus/dataconnect/transport-connector/mutations.gql
integrations/vidyanexus/dataconnect/transport-connector/queries.gql
integrations/vidyanexus/erp-query-templates/required-reads.gql.template
mobile/README.md
mobile/lib/main.dart
mobile/lib/main_driver.dart
mobile/pubspec.lock
mobile/pubspec.yaml
mobile/test/trip_lifecycle_test.dart
mobile/test/widget_test.dart
packages/stopiq_transport/.flutter-plugins-dependencies
packages/stopiq_transport/README.md
packages/stopiq_transport/analysis_options.yaml
packages/stopiq_transport/assets/images/AppBarImg.png
packages/stopiq_transport/assets/images/AppBarLight.png
packages/stopiq_transport/assets/images/school_bus.png
packages/stopiq_transport/lib/src/app.dart
packages/stopiq_transport/lib/src/core/design/app_text_styles.dart
packages/stopiq_transport/lib/src/core/design/app_theme.dart
packages/stopiq_transport/lib/src/core/design/design_tokens.dart
packages/stopiq_transport/lib/src/core/firebase/firebase_providers.dart
packages/stopiq_transport/lib/src/core/models/user_profile.dart
packages/stopiq_transport/lib/src/core/router/route_notifier.dart
packages/stopiq_transport/lib/src/core/router/router.dart
packages/stopiq_transport/lib/src/core/theme/theme_providers.dart
packages/stopiq_transport/lib/src/core/widgets/app_button.dart
packages/stopiq_transport/lib/src/core/widgets/app_card.dart
packages/stopiq_transport/lib/src/core/widgets/bottom_nav_shell.dart
packages/stopiq_transport/lib/src/core/widgets/metric_tile.dart
packages/stopiq_transport/lib/src/core/widgets/notification_bell.dart
packages/stopiq_transport/lib/src/core/widgets/status_pill.dart
packages/stopiq_transport/lib/src/core/widgets/stop_stepper.dart
packages/stopiq_transport/lib/src/features/admin/data/admin_repository.dart
packages/stopiq_transport/lib/src/features/admin/domain/bus_model.dart
packages/stopiq_transport/lib/src/features/admin/domain/driver_invite_model.dart
packages/stopiq_transport/lib/src/features/admin/domain/parent_invite_model.dart
packages/stopiq_transport/lib/src/features/admin/domain/route_model.dart
packages/stopiq_transport/lib/src/features/admin/domain/student_model.dart
packages/stopiq_transport/lib/src/features/admin/presentation/admin_providers.dart
packages/stopiq_transport/lib/src/features/admin/presentation/fleet_providers.dart
packages/stopiq_transport/lib/src/features/admin/presentation/guided_flow_providers.dart
packages/stopiq_transport/lib/src/features/admin/presentation/screens/admin_dashboard_screen.dart
packages/stopiq_transport/lib/src/features/admin/presentation/screens/admin_fleet_dashboard_screen.dart
packages/stopiq_transport/lib/src/features/admin/presentation/screens/guided_creation_flow_screen.dart
packages/stopiq_transport/lib/src/features/admin/presentation/screens/manage_buses_screen.dart
packages/stopiq_transport/lib/src/features/admin/presentation/screens/manage_routes_screen.dart
packages/stopiq_transport/lib/src/features/admin/presentation/screens/manage_students_screen.dart
packages/stopiq_transport/lib/src/features/admin/presentation/screens/route_review_screen.dart
packages/stopiq_transport/lib/src/features/auth/data/auth_repository.dart
packages/stopiq_transport/lib/src/features/auth/presentation/auth_providers.dart
packages/stopiq_transport/lib/src/features/auth/presentation/screens/login_screen.dart
packages/stopiq_transport/lib/src/features/driver/data/driver_repository.dart
packages/stopiq_transport/lib/src/features/driver/domain/route_submission_model.dart
packages/stopiq_transport/lib/src/features/driver/domain/trip_attendance_model.dart
packages/stopiq_transport/lib/src/features/driver/domain/trip_model.dart
packages/stopiq_transport/lib/src/features/driver/presentation/attendance_providers.dart
packages/stopiq_transport/lib/src/features/driver/presentation/driver_providers.dart
packages/stopiq_transport/lib/src/features/driver/presentation/screens/driver_home_screen.dart
packages/stopiq_transport/lib/src/features/driver/presentation/screens/driver_students_screen.dart
packages/stopiq_transport/lib/src/features/driver/presentation/screens/route_recording_screen.dart
packages/stopiq_transport/lib/src/features/driver/presentation/screens/stop_roster_sheet.dart
packages/stopiq_transport/lib/src/features/parent/data/parent_repository.dart
packages/stopiq_transport/lib/src/features/parent/presentation/parent_providers.dart
packages/stopiq_transport/lib/src/features/parent/presentation/screens/parent_home_screen.dart
packages/stopiq_transport/lib/src/features/parent/presentation/screens/stop_override_dialog.dart
packages/stopiq_transport/lib/src/integration/tenant_context.dart
packages/stopiq_transport/lib/src/integration/transport_module.dart
packages/stopiq_transport/lib/src/live/live_trip_repository.dart
packages/stopiq_transport/lib/stopiq_transport.dart
packages/stopiq_transport/pubspec.lock
packages/stopiq_transport/pubspec.yaml
packages/stopiq_transport/test/integration_test.dart
```
