# M1 — Stabilise and secure

Completed locally on 26 November 2026. Only the revised M1 was executed. D1–D5 are recorded in [DECISIONS.md](DECISIONS.md). Module extraction, the actual ERP Data Connect/StudentTransport schema and connectors, real maps/recording, background tracking and FCM delivery remain later milestones. No live Firebase/ERP data or deployment was changed. This folder has no Git metadata, so no commit could be created.

## Result

Operational clients and Functions use the named Firestore database `transport`; telemetry uses RTDB. Canonical token claims replace profile/phone-derived authority. Trusted callable transactions own trips and attendance; rules enforce tenant/branch, guardian and driver scope. Emulator-only fixtures and a validated default-to-transport migration rehearsal are provided. Riverpod and go_router remain in place. Maps, GPS playback/recording and notification mocks retain explicit `TODO(M3+)` markers.

## Correctness defects, root causes, fixes and regressions

The rows map to the correctness findings in the historical Phase 0 audit. `F` refers to `functions/test/transport.test.cjs`; `D` to `mobile/test/trip_lifecycle_test.dart`; `W` to the existing role-routing tests in `mobile/test/widget_test.dart`.

| Defect | Root cause | M1 fix | Regression evidence |
|---|---|---|---|
| Role/profile drift and stuck routing | Phone suffixes and Firestore profiles selected authority; inconsistent admin spelling and sample-school fallback | Decode validated canonical Auth claims, reject absent scope, show account error/sign-out; no client profile authority | D claims test; W four routing cases; F claims and callable handler tests |
| Approved stops unreadable; amendment targeted wrong route | Promotion omitted stop ID/time; UI supplied submission ID as parent route ID | Validate canonical stops, preserve/generate stable IDs/times/sequence; use `parentRouteId`; atomic review and active-route guard; preserve polyline simplification | F stop promotion, review and simplification tests |
| Wizard lost capacity/scope/assignments and left partial first step | Serialization kept empty scope, discarded capacity, replaced whole buses, split bus/route creation | Stamp token scope; persist capacity; transactionally prepare bus and draft route; update only editable metadata; prevent duplicate advances and active-bus edits; activation checks driver/roster/stops | F wizard atomicity/capacity test and active-assignment denial; analyzer checks mounted async contexts |
| Same-day trips reused attendance | IDs were bus/date/type, documents overwritten | Unique command/trip IDs, transactionally reserve assigned bus, idempotently reuse only the compatible active trip, reject completed command replay | F concurrent starts/fresh trip IDs/attendance snapshot test |
| Trip, bus and tracking disagreed after errors | Independent client writes and optimistic active state | Server-owned `starting → in_progress → closing → completed`; access grants/tombstones and retry recovery; permission preparation before start; retained assignment during recovery | F interrupted start/end recovery and concurrent lifecycle tests; D permission/start/end failures; HTTP smoke |
| Restart did not resume; metadata updates cancelled GPS | Restored ID alone; notifier depended on full changing bus record | Restore tracking from durable active trip and status; repository depends on stable selected bus ID; stale completed snapshots ignored | D restore/stream-error and provider metadata-stability tests |
| Simulation ended only locally; denied permission silently simulated | Separate UI/server end paths; fallback on permission failure | One durable end path for timers/UI; simulation emulator-only and opt-in; service/permission/subscription failures surface | D simulation completion, production simulation rejection and permission-denial tests |
| Clearing trip left old coordinates/times | `copyWith` null coalescing could not clear | Explicit position reset and fresh completed/start state | D reset and end/retry tests |
| Attendance query denied or empty | Unscoped collection group and stub stream; queries did not match rules | Scoped trip snapshot roster, driver-constrained queries, implemented live stream; effective stop comes from trip snapshot | F permitted driver queries and own-child attendance reads; date-specific snapshot test |
| Bulk boarding overwrote absences/completed rows; oversized writes | UI count filtered but payload did not; no batch limit | UI sends pending candidates; server enforces allowed current-state transitions; client chunks 100 per atomic command | F transition and lifecycle tests; D 251-student `[100,100,51]` chunk test |
| Stale timestamps, duplicate notifications and lost concurrent attendance edits | Mutable status triggers and unconditional updates | Expected-state individual commands; clear/reset timestamps; immutable command/student events; retry mismatches rejected; event-created mock trigger | F lifecycle/events/retry/reset and transition tests; HTTP attendance smoke |
| One-day overrides permanently changed the student master | Approval overwrote `defaultStopId` and ignored date | Approval validates guardian and route; master remains read-only; only matching-date trip snapshot uses override; dialog uses selected actual child/route | F override validation/master-preservation and matching-date-vs-future snapshot tests |
| Geofence duplicates/stale updates and server-local ETA clock | Racy marker creation, no trip gate/order guard, local timezone | Trip-scoped transactional detection marker, per-stop guardian ACL and radius, active-trip gate, monotonic position timestamp, Asia/Kolkata clock; `delivered:false` mock semantics | F concurrent geofence/deduplication, closed-trip trigger and midnight clock test |
| Parent sampled a fixed child/bus; misleading send success | Hardcoded identities and local-only dialogs | Own-child query and selection drive bus/route/override; invite/delay copy explicitly describes saved/mock state | F guardian query/ACL tests; W parent empty-assignment state |

The wizard remains a resumable draft workflow, not a single transaction spanning user interaction. ERP student assignment is explicitly unavailable until M2/M3 instead of writing a second student master. Full offline command replay, startup/platform recovery UI and visual/accessibility checks were not added to M1.

## Authorization closure

| Phase 0 finding | Enforcement and negative coverage |
|---|---|
| Any signed-in caller could provision roles / replace claims | `setRoleAndSchool` always denies; canonical role/scope validators on every callable; emulator-only seed/bootstrap. Tests reject anonymous/legacy roles, forged scope and role escalation, including HTTP. |
| Same-school parents could enumerate other children, buses, routes, users and invites | Guardian-constrained snapshot/trip/attendance/ETA/geofence reads; own-child queries; users self/admin; invites admin only. Tests exercise disallowed unfiltered queries and unrelated children/resources. |
| Global attendance lacked tenancy and any driver could alter it | Legacy paths deny all; scoped named-database records; direct client trip/attendance/event writes deny all, even admins; callable checks assigned bus and active trip. Tests cover wrong driver/branch/tenant, immutable events and completed trips. |
| Driver could overwrite arbitrary assigned-bus fields | No direct driver Firestore bus writes; server owns lifecycle and ACLs; RTDB permits only assigned, time-bounded trip position fields, validates ranges/timestamps, rejects access edits/deletion/extra fields. |
| Overrides lacked child ownership and could forge approval | Rules validate guardian relationship, caller parent ID, tenant/branch and pending create; only scoped admin callable reviews; date affects snapshot only. |
| Route submissions trusted client school/review fields | Token-scoped create rules require own UID and pending state; review callable validates actual route assignment, stops and immutable review transition. |
| Delay callable lacked bus/trip authorization | Strict payload, driver claim, branch-scoped trip plus current bus assignment and active-trip checks; response explicitly says no delivery. |
| Bootstrap/seed could modify real identities/data | All retained entry points require loopback emulator hosts and demo project; migrate apply is similarly guarded and refuses overwrite. |
| RTDB/default/Storage exposure | RTDB grant-based rules and indexes; default Firestore deny; unsupported Storage operations deny. Firestore and RTDB negative/positive tests pass. Storage emulator loads deny rules; no separate Storage SDK test was added. |

Cross-store recovery is explicit: Firestore reserves assignments during transitional states; RTDB grants remain telemetry authority until revoked or expired (eight-hour maximum). A failed end must be retried. There is no distributed atomic transaction across the two Firebase stores. ERP relationship revocation and reconciliation remain production prerequisites in M2.

## Flutter analysis

`flutter analyze`: **PASS, no issues**. The original two unused-import warnings and all 50 original info findings were cleared, along with findings introduced during M1. Formatting and current deprecation replacements are included across the existing UI files.

## Flutter tests

`flutter test`: **PASS, 14 tests** — four updated existing routing/widget tests plus ten new claim/lifecycle/recovery/provider/batching regressions. Tests use injected tracking/repository boundaries and do not assert native background GPS behavior.

## Functions build and lint

`npm run build`: **PASS**. `npm run lint`: **PASS**. Removed the undeclared TSLint command in favor of ESLint 9 + TypeScript ESLint flat configuration. Updated Functions/Admin SDKs and locked dependencies; `npm audit --omit=dev` reports **zero runtime vulnerabilities**. This does not claim the development dependency tree is audit-clean.

## Emulator rules and backend tests

`npm run test:emulators`: **PASS, 17 test groups**, against Auth, named/default Firestore, RTDB and Storage emulators. Tests seed the exact requested 1-tenant/2-branch/3-route/40-student/3-driver dataset. Positive assertions verify legitimate reads and commands; negative assertions cover tenant/branch, role, ownership, forbidden direct writes, payload tampering and legacy paths. Backend tests include concurrent starts, retries, partial cross-store failures, immutable events, promotion, overrides, migration validation and geofence ordering.

`npm run test:smoke`: **PASS**, real emulator Auth sign-in and callable HTTP start/attendance/end; anonymous start and client claim provisioning rejected. The immutable attendance trigger also executed in the Functions emulator. No production services were used. Target runtime is Node 22; these local runs used installed Node 24.13.0 and Java 21.

## Remaining P0 items

1. **ERP integration (M2):** verify the actual shared Firebase project and identity guard; add the agreed `StudentTransport(studentId, tenantId, branchId, routeId, pickupStopId, dropStopId, academicYearId, status)` schema/guarded connectors against the real ERP schema; implement read-only Data Connect snapshots, guardian-change revocation and reconciliation. No ERP schema exists in this workspace. Local student creation/CSV assignment now fails explicitly.
2. **Production cutover:** validate real legacy mappings/history, backup/rollback and named database provisioning; provision claims from ERP and deploy/rehearse the rules. The provided migration applies only to fresh emulators. Existing default-database production data was not touched.
3. **Real transport/device readiness (M3+):** replace map/recording mocks, configure Android/iOS location permissions/background behavior and real Firebase platform options, and verify release builds and physical-device recovery. M1 fixes permission/lifecycle logic but does not certify background delivery.
4. **Messaging and full parent experience (M3+):** actual FCM/APNs dispatch, idempotent delivery/outbox, guardian fan-out and device tokens; real maps, freshness, trip history and notification UX. Existing mocks remain labelled, with no false delivery claims. ETA is still straight-line and needs throttling/route progression.

No known unaddressed M1 trip/attendance defect or original authorization finding remains in the implemented local paths. The prerequisites above prevent calling the app production-ready. The rules tests cover the tested application model, not deployed ERP IAM or real-world guardian synchronization.

## How to run

See [M1_RUNBOOK.md](M1_RUNBOOK.md) for install/check commands, Java setup, `npm run serve`, guarded seed, fixture accounts, Flutter emulator flags, migration input and dry-run/apply instructions. Stop after M1; do not proceed to M2 automatically.

## Files changed

The following 71 source/configuration/documentation files differ from the Phase 0 fingerprint (including additions). Formatting and analyzer cleanup account for the design/widget files. Dependency caches, native build caches, logs and generated Functions JavaScript are excluded.

```text
.gitignore
database.rules.json
docs/DECISIONS.md
docs/M1_REPORT.md
docs/M1_RUNBOOK.md
docs/STOPIQ_STATUS.md
firebase.emulators.json
firebase.json
firestore.default-deny.rules
firestore.indexes.json
firestore.rules
functions/eslint.config.mjs
functions/package-lock.json
functions/package.json
functions/scripts/migrate.cjs
functions/scripts/seed.cjs
functions/scripts/smoke.cjs
functions/src/eta_helper.ts
functions/src/geometry.ts
functions/src/index.ts
functions/src/transport.ts
functions/test/transport.test.cjs
mobile/lib/core/design/app_text_styles.dart
mobile/lib/core/design/app_theme.dart
mobile/lib/core/design/design_tokens.dart
mobile/lib/core/firebase/firebase_providers.dart
mobile/lib/core/models/user_profile.dart
mobile/lib/core/router/router.dart
mobile/lib/core/theme/theme_providers.dart
mobile/lib/core/widgets/app_button.dart
mobile/lib/core/widgets/app_card.dart
mobile/lib/core/widgets/bottom_nav_shell.dart
mobile/lib/core/widgets/metric_tile.dart
mobile/lib/core/widgets/notification_bell.dart
mobile/lib/core/widgets/status_pill.dart
mobile/lib/core/widgets/stop_stepper.dart
mobile/lib/features/admin/data/admin_repository.dart
mobile/lib/features/admin/domain/bus_model.dart
mobile/lib/features/admin/domain/route_model.dart
mobile/lib/features/admin/presentation/admin_providers.dart
mobile/lib/features/admin/presentation/fleet_providers.dart
mobile/lib/features/admin/presentation/guided_flow_providers.dart
mobile/lib/features/admin/presentation/screens/admin_dashboard_screen.dart
mobile/lib/features/admin/presentation/screens/admin_fleet_dashboard_screen.dart
mobile/lib/features/admin/presentation/screens/guided_creation_flow_screen.dart
mobile/lib/features/admin/presentation/screens/manage_buses_screen.dart
mobile/lib/features/admin/presentation/screens/manage_routes_screen.dart
mobile/lib/features/admin/presentation/screens/manage_students_screen.dart
mobile/lib/features/admin/presentation/screens/route_review_screen.dart
mobile/lib/features/auth/data/auth_repository.dart
mobile/lib/features/auth/presentation/auth_providers.dart
mobile/lib/features/auth/presentation/screens/login_screen.dart
mobile/lib/features/driver/data/driver_repository.dart
mobile/lib/features/driver/domain/route_submission_model.dart
mobile/lib/features/driver/presentation/attendance_providers.dart
mobile/lib/features/driver/presentation/driver_providers.dart
mobile/lib/features/driver/presentation/screens/driver_home_screen.dart
mobile/lib/features/driver/presentation/screens/driver_students_screen.dart
mobile/lib/features/driver/presentation/screens/route_recording_screen.dart
mobile/lib/features/driver/presentation/screens/stop_roster_sheet.dart
mobile/lib/features/parent/presentation/parent_providers.dart
mobile/lib/features/parent/presentation/screens/parent_home_screen.dart
mobile/lib/features/parent/presentation/screens/stop_override_dialog.dart
mobile/lib/main.dart
mobile/pubspec.lock
mobile/pubspec.yaml
mobile/test/trip_lifecycle_test.dart
mobile/test/widget_test.dart
scripts/bootstrap_admin.js
scripts/seed_phone_users.js
storage.rules
```

Generated plugin outputs refreshed by Flutter dependency resolution:

```text
mobile/.flutter-plugins-dependencies
mobile/android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java
mobile/ios/Runner/GeneratedPluginRegistrant.m
```

`functions/lib/` was rebuilt from TypeScript and is ignored generated output.
