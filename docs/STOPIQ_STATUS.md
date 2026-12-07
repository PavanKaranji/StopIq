# B3 current status — 6 December 2026 (Asia/Kolkata)

B1/B2/B2.1 are accepted. B3 adds default-off ERP transport access administration and automatic guardian capabilities, driver phone-proof exchange, ERP parent/admin login, bounded transport-token renewal and offline SQLite queue authorization. The detailed current evidence and limitations are in [B3_REPORT.md](B3_REPORT.md); the integration contract is 1.1.0-b3. Both repos remain on `stopiq-integration`. No deployment, cloud/Neon access, downloads, real credentials or real SMS/push occurred.

Verified on Node 22.23.5: Functions build/lint/contract checks; ERP existing 167 cases in each flag state; 27 ERP regression tests; local PostgreSQL 16.16 B3 (8) and B2.1 (12) tests, including real gateway/API parity and rollback. Flutter analysis is clean with 27 package and 16 mobile tests passing. React typecheck and local enabled-screen bundle pass. All 83 Functions/emulator tests pass; details are recorded in B3_REPORT.md.

Staging remains gated: isolated project/database setup and reviewed non-demo signer/network/App Check binding; physical phone/GPS/background-auth tests; browser interaction; historical driver mapping; bridged document uploads. ERP-to-Firebase revocation uses outbox delivery plus five-minute leases, not atomic zero-delay revocation. A confirmed client revocation blocks uploads until explicit recovery. No later phase was started.

---

## Historical B1 report

# B1 current status — 4 December 2026 (Asia/Kolkata)

Phase A is accepted. B1 implementation and provisional Node 24 verification are ready, but **B1 is not complete until the full Node 22 verification passes**. VidyaNexusTheApp is unchanged. No deployment, cloud project, real credential, Neon database or real push was accessed.

The current integration is scoped ERP HTTP API + durable outbox + transport-only Firebase identity bridge, with separate apps first. The Data Connect patch is archived and disabled. See [ERP_CONTRACT.md](ERP_CONTRACT.md), [OpenAPI](erp.openapi.json) and [B1_REPORT.md](B1_REPORT.md) for exact endpoint/schema, file, test and B2 handoff details.

Verified **run on Node 24**: Functions build/lint/contract checks, 78 emulator tests and 18 overlapping strict-rules tests. Flutter checks on that verification host are clean, with 16 mobile and 22 package tests passing. Real signer/ERP binding, client grant renewal, bridged document uploads and cloud/device behavior remain unverified; the report lists their explicit limits. Production remains NO-GO. Do not begin B2.

---

The earlier milestone reports below remain historical evidence, superseded for ERP integration by B1 above.

# M6 current status — 3 December 2026 (Asia/Kolkata)

M1–M5 are accepted. **M6 preparation is implemented; production and a real pilot remain NO-GO.** No deployment, production data change or real-user push was performed. The VidyaNexus repository and real staging/device credentials are unavailable here.

M6 adds a local merge installer, namespaced transport claims that preserve host roles, strict host rules, reusable ERP gateway contracts, explicit historical trip mapping with idempotent import and conflict-safe rollback, App Check wiring, per-tenant expiring live-send gates, a bounded system-health screen, load/failure tooling, monitoring definitions, release build configurations and cutover/pilot/store documentation. The load rehearsal exposed pessimistic notification-audit contention; optimistic versioned audit updates now pass the same rehearsal. Riverpod/go_router and the named transport database remain in place.

Verified locally: Functions lint/build and connector static checks; 62 backend emulator tests; nine strict-host rules/readiness checks (overlapping the main suite, including the final history rollback guard); clean Flutter analysis, 16 mobile and 22 shared-package tests; authenticated operations and full-trip notification/PubSub dry-run smoke; web release, Android debug APK and unsigned iOS simulator compilation. A 20-bus/600-student emulator rehearsal produced 60 domain events and 1,800 dry-run deliveries, drained its outbox and sent zero real pushes. This does not measure deployed Functions or Pub/Sub capacity.

Current evidence and file inventory: [M6_REPORT.md](M6_REPORT.md). Required owner/status checklist: [GO_NO_GO.md](GO_NO_GO.md). Remaining release gates include real ERP binding/relationships and existing role guards, backup/cutover ownership, signed builds/App Check, physical background GPS and APNs/FCM, staging monitoring/cost/scale, accessibility/Kannada PDF review, privacy/retention approval and dependency/security review. npm audit retains 19 dependency findings (6 high in development chains, 13 moderate overall; production-only tree has 6 moderate). The managed security-scan launcher timed out; no independent scan result is claimed.

---

The M5 and earlier sections below are historical snapshots, superseded by M6 above.

# M5 current status — 2 December 2026 (Asia/Kolkata)

M1–M4 accepted. M5 adds real branch-scoped admin operations, ERP StudentTransport assignment, private vehicle documents, immediate driver revocation, AM/PM route schedules, bounded fleet/history, incident workflows, seven CSV/PDF reports, daily aggregates, expiry reminders, parent/driver polish, retention and privacy hooks. No VidyaNexus cutover or production deployment was performed.

Current implementation, verification evidence, exact file inventory and remaining P0 release gates: [M5_REPORT.md](M5_REPORT.md). Configuration and local demo: [OPERATIONS.md](OPERATIONS.md). Host connector patch: [M5 integration](../integrations/vidyanexus/m5-operations/README.md).

Remaining P0 gates are external host/staging/device validation: VidyaNexus connector/IAM, production report signing/indexes/scheduler/load, physical GPS and APNs/FCM regression after FlutterFire alignment, accessibility/device document picking, and institution-owned retention/privacy/source/backup handling. These are detailed in the M5 report. No runtime sample admin data or notification mocks were introduced.

---

The M4 and earlier sections below are historical snapshots, superseded by the report above.

# M4 current status — 28 November 2026 (Asia/Kolkata)

M1–M3 accepted. M4 implements device registration, eleven server domain events, durable Pub/Sub fan-out, scoped multi-device delivery, preferences/localization, inbox/deep links, SOS and admin broadcasts/audit. Notification mocks and log-only handlers were removed. No production deployment or actual FCM send was performed.

Verification: Flutter analysis clean; 15 mobile and 12 package tests; Functions lint/build; 38 emulator tests; actual GPS-to-Pub/Sub dry-run full-trip smoke. Native build results and exact files are tracked in [M4_REPORT.md](M4_REPORT.md). Configuration/run instructions: [NOTIFICATIONS.md](NOTIFICATIONS.md).

Remaining P0 release gates: real APNs/FCM device matrix and signed provisioning, staging delivery/scale/dead-letter monitoring/retention, M3 physical background-GPS reliability, M2 VidyaNexus binding and authorized production cutover. Deterministic events prevent retry duplicates; ambiguous external delivery is quarantined, not claimed as exactly-once.

---

The following M3/Phase 0 sections are historical snapshots; their deferred/mock findings are superseded by the milestone reports above.

# StopIQ — current status after M3

Updated **28 November 2026 (Asia/Kolkata)**. M1/M2 were accepted. M3 implements real maps/GPS and the live tracking loop; M4 is not implemented. The Phase 0 audit below is historical, not a description of the current code.

Current evidence: [M3_REPORT.md](M3_REPORT.md), [RUNBOOK.md](RUNBOOK.md), [DEVICE_TEST_PLAN.md](DEVICE_TEST_PLAN.md), [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md). Earlier integration evidence remains in M1_REPORT.md, M2_REPORT.md and INTEGRATION.md.

| Area | Current state |
|---|---|
| Module/stores/auth | Shared package; Riverpod/go_router; trusted claims; named Firestore `transport`; scoped RTDB grants. D1–D5 retained. |
| Maps/recording | Google Maps with actual route/stops/animated bus, follow/recenter/theme; GPS recorder and admin stop/order editor. Keys are external configuration. |
| Driver tracking | Android foreground location service / iOS CoreLocation; permission rationale and fallback; SQLite FIFO; adaptive sampling; pending-end recovery; attendance and ordered stop commands; history summary. |
| Parent/ETA | Real child selection and RTDB position/ETA; last capture time and >60 s stale indicator; server along-polyline ETA with smoothed speed and ten-second throttle. |
| Emulator demo | Assigned-driver authenticated GPS replay; actual trigger smoke test; matching explicit RTDB instance across Functions/seed/clients. |
| Verification | App/package analyzers clean; 15 app + 11 package tests; 28 emulator groups; Functions build/lint, GraphQL contracts and real callable/RTDB/PubSub smoke pass. Native build outcome/limitations are in M3_REPORT.md. |
| Remaining P0 | Physical-device background reliability and signed/keyed native verification; staging ERP binding/claims/change publishing; production cutover; scale/retention/recovery testing. M4 notification delivery remains deferred. |

No production data or unrelated ERP table was changed. Physical-device behavior is **not verified**. See the explicit release gates rather than treating automated tests as device certification.

---

## Historical Phase 0 audit (unchanged baseline narrative)

# StopIQ — Phase 0 implementation audit

Audit date: **26 November 2026 (Asia/Kolkata)**. Scope: the supplied StopIQ workspace, its first-party Flutter/native code, Firebase configuration/rules, Cloud Functions, scripts, tests, manifests and lockfiles. **Phase 0 only; Phase 1 has not started.**

## Executive assessment and evidence limits

StopIQ is a substantial Flutter prototype, not yet a production transport module. Admin CRUD, route setup/review, driver trip writes, attendance writes and server-side ETA calculations exist. Maps are painted grids, route recording generates random coordinates, notifications only log mock dispatches, and the parent experience is tied to one sample child/bus. Authorization, trip integrity, platform location configuration and ERP integration are release blockers.

This is a source audit plus local analysis/tests, not verification of a deployed Firebase project or an on-device journey. No production data was read or changed, no seed scripts were executed, and no deployment was attempted. Emulator authorization tests, physical-device background tracking, APNs/FCM delivery and native release builds were not run. Generated build outputs and vendored dependencies were inventoried but are not evidence of current deployed behavior.

The workspace has **no Git repository metadata** (`git status` reports “not a git repository”) and no applicable `AGENTS.md` was found. There are 49 Dart files under `mobile/lib`, one Dart test file, two TypeScript source files and two administrative scripts. Existing source/configuration files were fingerprinted for a final unchanged-file check. This report is the only intended repository addition; validation may create ignored/generated caches.

Status definitions:

- **DONE**: the narrowly named behavior is implemented in the source; this does not certify deployment or production readiness.
- **PARTIAL**: meaningful implementation exists, with missing integration, correctness, security or operational behavior.
- **STUB**: visible UI or API shell uses mock data, a no-op, simulated success or an empty implementation.
- **MISSING**: no implementation found in the audited first-party source/configuration.

Paths below are repository-relative. When a missing feature has no file, its row cites the nearest relevant implementation and the inspected configuration.

## 1. Repository map and technology

```text
StopIq/
├── .firebaserc                    # default project: stop-iq
├── firebase.json                 # Firestore rules, Functions, three emulators
├── firestore.rules
├── functions/
│   ├── src/index.ts              # five exported first-generation functions
│   ├── src/eta_helper.ts         # Haversine and clock ETA
│   ├── lib/                      # existing generated JS/source maps
│   ├── package.json / package-lock.json / tsconfig.json
│   └── node_modules/             # existing dependencies
├── scripts/
│   ├── bootstrap_admin.js        # modifies Auth claims and users profile
│   └── seed_phone_users.js       # creates/updates demo Auth and Firestore data
├── mobile/
│   ├── lib/main.dart / app.dart
│   ├── lib/core/                 # design tokens, widgets, theme, router, Firebase, user model
│   ├── lib/features/auth/        # repository, providers, login screen
│   ├── lib/features/admin/       # repository, models, providers, seven screens
│   ├── lib/features/driver/      # repository, models, providers, four screens/sheets
│   ├── lib/features/parent/      # providers, home screen, override dialog
│   ├── android/ / ios/ / web/    # platform shells
│   ├── assets/images/           # bus image and light/dark app bars
│   ├── test/widget_test.dart
│   ├── pubspec.yaml / pubspec.lock / analysis_options.yaml
│   └── build/, .dart_tool/, build_verbose*.txt, test_output.log
├── build/                       # existing generated outputs
└── docs/STOPIQ_STATUS.md         # this audit
```

### Flutter and application structure

- Installed SDK: **Flutter 3.38.8 stable**, framework revision `bd7a4a6b55`, **Dart 3.10.7**, DevTools 2.51.1, observed using `flutter --version`. `mobile/.metadata` records the matching framework revision. There is no FVM/toolchain pin; `pubspec.yaml` requires Dart `^3.10.7`; the lockfile requires Flutter `>=3.38.4`.
- App package `stopiq`, version `1.0.0+1`, unpublished. One application entry point; no `packages/stopiq_transport`, ERP mounting adapter, driver entry point or product flavors.
- State management: **Riverpod**, locked to `flutter_riverpod 2.6.1`, using providers, `StateProvider`, `StateNotifierProvider`, `StreamProvider` and `AsyncValue`. Preserve this existing solution during migration.
- Routing: **go_router 17.3.0**. Paths `/`, `/login`, `/admin`, `/admin/fleet`, `/admin/setup`, `/driver`, `/parent`; the root is a spinner. Other screens are pushed with `Navigator`/`MaterialPageRoute` or embedded as tabs. Guards use the Firestore `UserProfile.role`, not decoded token claims (`mobile/lib/core/router/router.dart`).
- Feature-first folders and repositories exist for auth/admin/driver. Parent providers, attendance providers and override approval still access Firestore directly. Firebase singletons are exposed through providers, rather than a host-supplied auth/tenant interface.
- Design system: `mobile/lib/core/design/{design_tokens,app_theme,app_text_styles}.dart`, reusable cards/buttons/status pills/stop stepper, and persisted light/dark/system theme in `core/theme/theme_providers.dart`. Theme colors depend on mutable static `AppColors.isDark`, which requires care when embedding in another app.

### Complete declared package inventory

| Type | Packages and declared constraints |
|---|---|
| Flutter SDK | `flutter` (SDK) |
| Runtime | `cupertino_icons ^1.0.8`, `google_fonts ^8.1.0`, `firebase_core ^2.15.0`, `firebase_auth ^4.7.0`, `cloud_firestore ^4.8.0`, `flutter_riverpod any`, `go_router any`, `freezed_annotation any`, `json_annotation any`, `geolocator any`, `shared_preferences ^2.5.5`, `csv ^8.0.0`, `package_info_plus ^8.0.0` |
| Development | `flutter_test` (SDK), `flutter_lints ^6.0.0`, `build_runner ^2.15.1`, `freezed ^3.2.5`, `json_serializable ^6.14.0` |
| Override | `firebase_auth_web: 5.8.12` |

Selected resolved versions: Firebase Core 2.32.0, Auth 4.20.0, Firestore 4.17.5, Geolocator 14.0.2, Google Fonts 8.2.0, Shared Preferences 2.5.5, CSV 8.0.0. Models are manually written; generation packages do not imply generated immutable models are used. Unbounded `any` constraints and the web auth override warrant compatibility review, not an automatic upgrade during this audit.

Functions: TypeScript strict mode, CommonJS, ES2020, `noImplicitReturns`, `noUnusedLocals`, `skipLibCheck`; package engine Node **18**, whereas the local executable is Node **24.13.0**. Dependencies: `firebase-admin ^11.8.0` (locked 11.11.1), `firebase-functions ^4.3.1` (4.9.0), TypeScript `^5.0.0` (5.9.3). No zod, Functions test framework or rules-test dependencies. The lint script calls undeclared `tslint`.

### Firebase and platform wiring

| Service | Status and evidence |
|---|---|
| Firebase initialization | `main.dart` calls `Firebase.initializeApp()` without explicit platform options; failures are logged and startup continues. No `firebase_options.dart`. |
| Firebase Auth | **Wired**: email/password, phone OTP, sign-out, auth stream; `features/auth/data/auth_repository.dart`. Custom claims are set by backend/scripts, but UI role selection comes from a separate Firestore profile. |
| Firestore | **Wired**, default database: `FirebaseFirestore.instance` and `admin.firestore()`. Stores both durable records and high-frequency bus coordinates. No named `transport` database configuration. |
| Realtime Database | **MISSING**: no Flutter dependency, live-trip path, RTDB rules, trigger or emulator configuration. |
| FCM | **STUB**: Functions print `[FCM MOCK ...]`; no messaging send call, token storage, Flutter messaging package, channel, APNs entitlement or notification deep-link handler. |
| Cloud Functions | Five first-generation functions in `functions/src/index.ts`, configured for deployment; no Flutter `cloud_functions` package/callable client. Deployment is unverified. |
| Cloud Storage | Bucket metadata exists in Android Firebase config, but no client Storage usage, document upload/export pipeline, Storage rules or emulator config. |
| Maps SDK | **MISSING**: no map package/native Maps configuration. `CustomPainter` grids are used for route setup/review and parent/fleet “maps.” |
| Data Connect/PostgreSQL | **MISSING**: no schema, connectors, generated SDK, queries/mutations or synchronization code. |
| Analytics | Native Android Firebase Analytics dependency in `android/app/build.gradle.kts`; no product analytics instrumentation found in Dart. |

Project identifiers: `.firebaserc` and `mobile/android/app/google-services.json` identify **`stop-iq`**, project number **680135345365**, bucket **`stop-iq.firebasestorage.app`**. Android application ID and iOS bundle ID are `com.stopiq.stopiq`. Firebase client API key metadata is present in the Android configuration; no key values are reproduced here. No environment-specific Firebase projects or flavors are declared. The actual VidyaNexus project identity is not available in this workspace, so project sharing cannot be verified.

Android applies the Google Services Gradle plugin and Java/Kotlin 17 settings. Release signing currently uses the debug signing configuration. iOS targets 13.0, with a default plugin-registering `AppDelegate`; no `GoogleService-Info.plist` or Firebase options are present. The web directory is a Flutter shell without supplied Firebase options. Android configuration is the most complete, but no platform release build was verified.

## 2. Role feature matrices and complete screen inventory

### Shared authentication and shell

| Feature/screen | Admin | Driver | Parent | Evidence and limits |
|---|---|---|---|---|
| LoginScreen: email/password, phone OTP | PARTIAL | PARTIAL | PARTIAL | `features/auth/presentation/screens/login_screen.dart`, `auth_providers.dart`, `data/auth_repository.dart`: real calls, validation, resend cooldown and error/loading feedback. New-user/profile resolution conflicts with rules; no ERP auth adapter. Phone formatter defaults to +91. |
| Role home navigation | PARTIAL | PARTIAL | PARTIAL | `core/router/router.dart`, `route_notifier.dart`: profile-based guards; unknown role signs out, missing/error profile can strand the user on a spinner. |
| Sign-out | DONE | DONE | DONE | Home screen actions call `AuthRepository.signOut()`. Tracking shutdown/recovery on identity changes is not separately tested. |
| Theme selection | DONE | DONE | DONE | Each role's settings/More view calls `ThemeModeNotifier`, which persists the preference. |
| Notification bell/menu | STUB | STUB | STUB | Home screens have fixed unread counts (5/3/2) and empty tap handlers; `core/widgets/notification_bell.dart` supplies presentation only. |

### Transport Admin

All screen paths in this table begin `mobile/lib/features/admin/presentation/screens/` unless qualified.

| Screen or feature | Status | Implemented behavior and gaps |
|---|---|---|
| `admin_dashboard_screen.dart` — dashboard | PARTIAL | Live bus/student/route counts; navigation to management, fleet and setup; school branding and overview bus markers are sample content. |
| Dashboard Requests tab | PARTIAL | Lists pending driver submissions and parent overrides with real review/approval writes; underlying stop and override correctness defects remain. |
| Dashboard More/coordinator profile | PARTIAL | Persisted theme controls; coordinator/school description is static. |
| `manage_buses_screen.dart` and AddBus sheet — vehicles | PARTIAL | List/register plate, assign a route/driver on creation; mock driver option when no users exist. No complete vehicle editing/deactivation/documents flow. Wizard capacity field is not persisted in `BusModel`. |
| Drivers/invites | PARTIAL | Driver query and assignment dropdowns; wizard writes `driverInvites` documents. No dedicated driver-management screen, ERP staff lookup, delivered invitation, acceptance or account-linking workflow. |
| `manage_routes_screen.dart` — route list/edit entry | PARTIAL | Real route list, ordered stops, draft status and wizard resume. Old `_AddRouteSheet` remains in source but current create/edit entry points open the wizard. |
| `guided_creation_flow_screen.dart` — four-step setup | PARTIAL | Creates bus/draft route, stops, bus/driver links, CSV roster/invite documents, activates route. Writes empty `schoolId` fields; some failures lack handling; activation only checks bus and stops. |
| Route builder on map | STUB | Wizard maps taps on a painted grid to invented coordinates near 13.028/77.590; no geographical map/draw SDK. |
| Ordered stop management and schedules | PARTIAL | Embedded stop arrays with IDs, sequence and one `scheduledTime`; wizard can add/remove stops. No separate pickup/drop schedules or reusable stop entity; promoted recorded stops lose mandatory fields. |
| `route_review_screen.dart` — recorded route approval | PARTIAL | Rename/delete stops, nudge coordinates, adjust radius, approve/reject/request changes; painted map, no actual map dragging. Approval Function creates incompatible stop data; reviewer UID not written by repository. |
| `manage_students_screen.dart` and AddStudent sheet | PARTIAL | Lists and manually creates local students, links single parent/bus/default stop. No ERP class/student selector, stable ERP student identity or complete reassignment workflow. |
| Bulk student-to-stop assignment | PARTIAL | Wizard parses pasted CSV, resolves stop names and batches writes. Generates new student/parent IDs and invites, duplicating master data; no ERP import or duplicate reconciliation. |
| `admin_fleet_dashboard_screen.dart` — fleet/delay dashboard | PARTIAL | Streams active buses, delay counts/lists and pending overrides with empty/loading/error states. Map puts every marker at the center; no geographic plotting, staleness handling or incident management. |
| Stop override approval | PARTIAL | `presentation/fleet_providers.dart` batches status + student default-stop changes. Approval applies immediately and permanently despite requested date; no expiry/reversion. |
| Trip history | MISSING | Trip documents exist via driver repository, but no admin history query/screen. |
| Attendance reporting/CSV/PDF/distance/delay reports | MISSING | No export pipeline or report screens; CSV package is used for roster input, not reports. |
| Notification templates/admin broadcast | MISSING | No template store/editor, broadcast command, recipient resolver or messaging pipeline. |
| SOS/incident response | MISSING | Delay display is the nearest existing feature; no SOS event, incident queue or escalation. |
| Offline operations | MISSING | No application outbox, pending-sync status, reconnect reconciliation or conflict policy. |

### Driver

Paths begin `mobile/lib/features/driver/` unless qualified.

| Screen or feature | Status | Implemented behavior and gaps |
|---|---|---|
| `presentation/screens/driver_home_screen.dart` — home | PARTIAL | Assigned bus/route streams, prominent trip buttons, schedule/stop roster entry. Sample school, fallback plate and “1.2 km away” remain; many stream failures collapse to fallback values. |
| Trip start/stop, pickup/drop | PARTIAL | `data/driver_repository.dart` creates/completes trip documents; `TripNotifier` updates bus status. Operations are separate, IDs repeat per bus/date/type, no server transition guard or durable location-service recovery. |
| Live GPS streaming | PARTIAL | `presentation/driver_providers.dart` listens to Geolocator and writes Firestore after movement threshold; heartbeat and stationary delay timer. No RTDB, speed/heading, background-service configuration or stream error handling. |
| Background GPS / low battery / GPS-off warnings | MISSING | Generic `LocationSettings` only; no foreground notification/wakelock setup, service-enabled checks, battery detection, native background modes or recovery process. |
| Next-stop guidance | STUB | Stop stepper progress derives from simulation step, including during real tracking; next-stop distance is static. No navigation/actual stop-arrival progression. |
| Route Recording Dashboard tab | PARTIAL | Submission history/status and admin feedback are queried; driver submission query needs an index not supplied in repo. “Re-record / Amend” passes submission ID as `parentRouteId`. |
| `presentation/screens/route_recording_screen.dart` | STUB | Real submission persistence, pause/undo/sample UI, but recording and jitter sampling use `Random()` around mock coordinates; no GPS readings. |
| `presentation/screens/driver_students_screen.dart` — roster | PARTIAL | Real assigned-student query and individual boarded/absent toggles. Attendance query is an unscoped collection-group read with local filtering, inconsistent with rules. |
| `presentation/screens/stop_roster_sheet.dart` — attendance | PARTIAL | Individual status cycle and bulk boarded/deboarded writes; no QR/NFC adapter or server state validation. Bulk button count filters pending students but writes the entire stop roster, including absent students. |
| Notify Delay dialog | STUB | Waits one second and shows a success snackbar; does not call `notifyTripDelay`. Backend function also only logs mock notification dispatch. |
| Settings tab | PARTIAL | Real theme preference; no operational permission/battery/offline settings. |
| Skip stop | MISSING | No persisted skipped-stop state or action in home/roster/repository. |
| SOS | MISSING | No command, incident record or alert dispatch. |
| Trip history | MISSING | Route-submission history exists, but no completed-trip history view. |
| Durable offline queue | MISSING | No outbox/replay/conflict resolution; in-memory notifier and timers are not a durable queue. |

### Parent

Paths begin `mobile/lib/features/parent/` unless qualified.

| Screen or feature | Status | Implemented behavior and gaps |
|---|---|---|
| `presentation/screens/parent_home_screen.dart` — child/bus status | PARTIAL | Reads real bus and ETA streams but always for `bus_1`; child name/class/stop are hardcoded, with no guardian-to-child lookup. |
| Live parent map | STUB | Painted grid and centered bus icon; coordinates are text only; speed is fixed at `35 km/h`. No actual map, route geometry display or notification deep link. |
| ETA | PARTIAL | `presentation/parent_providers.dart` streams backend-generated stop ETA values with loading/error/empty feedback. No child-specific selection, route-aware calculation, passed-stop exclusion or stale-data indicator. |
| Geofence arrival alerts | PARTIAL | Server computes distance/geofence and writes stop-level `alertSent`; delivery is mock, UI switches do not control the backend. |
| Push notifications | STUB | Mock backend logs and fixed notification badge; no token registration, delivery, foreground/background handling or inbox. |
| Boarded/dropped confirmation | MISSING | Driver records exist but parent home has no attendance subscription/confirmation; “Attendance” service tile has an empty handler. |
| Multi-child support | STUB | Static child card and dropdown icon without selection behavior. Single fixed sample child. |
| `presentation/screens/stop_override_dialog.dart` | PARTIAL | Date/reason/stop form writes an override, but child/original stop are fixed and stops come from the first school route. No own-child restriction in rules. |
| Profile and Notifications tabs | STUB | Both display “Feature coming soon.” |
| Settings tab | PARTIAL | Theme persists; alert beep toggles are widget-local booleans, with no persistence/audio/send integration. |
| Mute and quiet hours | MISSING | No preference model, persistence or server suppression rules. |
| English/Kannada | PARTIAL | English strings exist; no Kannada resources, locale selector or localization delegates. |
| Schedule, Bus Info, Contact Driver, other ERP service tiles | STUB | Display-only cards or empty handlers, including Homework/Fees/Notices/More. |
| Trip history | MISSING | No child-specific completed-trip query/screen. |
| SOS receipt/incident status | MISSING | No event or parent-facing handling. |
| Offline handling | MISSING | No explicit disconnected/stale/pending UI or recovery behavior; Firestore SDK cache behavior alone is not the requested workflow. |

## 3. Implemented data model, indexes, rules and Functions

### Firestore paths and fields

All paths use the default Firestore database. No path or model supplies the required `tenantId + branchId` pair. School IDs are sometimes path-only, empty in document fields, or replaced by a sample fallback.

| Path | Fields written/read | Evidence |
|---|---|---|
| `users/{uid}` | `uid`, `email`, optional `phoneNumber`, `name`, scalar `role`, `schoolId`, `createdAt`, `updatedAt` | `core/models/user_profile.dart`, `core/firebase/firebase_providers.dart`, `setRoleAndSchool`, scripts |
| `schools/{schoolId}` | `schoolId`, `name`, `address`, `createdAt`, `updatedAt` in demo seed | `scripts/seed_phone_users.js` |
| `schools/{schoolId}/config/default` | `averageSpeedKmh`, `geofenceRadiusMeters`, `updatedAt`; driver also reads `movementThresholdMeters`, `heartbeatIntervalSeconds`, `trafficDetectionMinutes` | seed, `driver_repository.dart`, `onBusLocationUpdate` |
| `schools/{schoolId}/buses/{busId}` | `busId`, `schoolId`, `plateNumber`, nullable `routeId`, `driverId`, `currentLat`, `currentLng`, `status`, `estimatedDelayMinutes`; runtime adds server timestamps `lastWrittenAt`, `lastHeartbeatAt` | `admin/domain/bus_model.dart`, admin/driver repositories |
| `schools/{schoolId}/routes/{routeId}` | `routeId`, `schoolId`, `name`, `polyline: [{lat,lng}]`, `stops`, `routeSetupStatus`, nullable `busId`, `driverId` | `admin/domain/route_model.dart`, admin repository, route promotion Function |
| Embedded `stops[]` within each route document | Flutter requires `stopId`, `name`, `lat`, `lng`, `sequence`, `scheduledTime`; promotion instead emits `name`, `lat`, `lng`, `radiusMeters`, `sequence` | `RouteStop.fromJson`, `onRouteSubmissionWrite` |
| `schools/{schoolId}/students/{studentId}` | `studentId`, `schoolId`, `name`, single `parentId`, `busId`, single `defaultStopId` | `admin/domain/student_model.dart`, manual/CSV creation, demo seed |
| `schools/{schoolId}/driverInvites/{inviteId}` | `inviteId`, `schoolId`, optional `phone`, `email`, `status` (pending/accepted), `createdBy`, `createdAt` | `driver_invite_model.dart`, admin repository; wizard uses `createdBy: admin_user` |
| `schools/{schoolId}/parentInvites/{inviteId}` | `inviteId`, `schoolId`, `studentId`, optional `phone`, `email`, `status`, `createdAt` | `parent_invite_model.dart`, wizard; no acceptance processor |
| `schools/{schoolId}/overrides/{overrideId}` | `overrideId`, `studentId`, `studentName`, `parentId`, `parentName`, date `YYYY-MM-DD`, `status`, `originalStopId`, `overrideStopId`, `reason`; approval adds `updatedAt` | parent providers/dialog; admin fleet providers |
| `schools/{schoolId}/buses/{busId}/etas/{stopId}` | `stopId`, `stopName`, `distanceRemainingMeters`, `etaMinutes`, `etaTime`, server `updatedAt` | `onBusLocationUpdate`, parent ETA provider |
| `schools/{schoolId}/buses/{busId}/alerts/{stopId}` | `stopId`, `alertSent`, `sentAt`; deleted when bus goes offline | `onBusLocationUpdate`; this is not a delivery/audit log |
| `tripAttendance/{busId}/trips/{tripId}` | `tripId`, `busId`, `routeId`, `driverId`, `type` pickup/drop, `status` in_progress/completed, `startedAt`, optional `completedAt` | driver repository and `driver/domain/trip_model.dart` |
| `tripAttendance/{busId}/trips/{tripId}/stops/{stopId}/students/{studentId}` | `studentId`, `studentName`, `stopId`, `status` not_boarded/boarded/absent/deboarded, optional `boardedAt`, `deboardedAt`, `markedBy`, `markedVia` individual/bulk | driver repository and `trip_attendance_model.dart` |
| `schools/{schoolId}/buses/{busId}/attendance/{studentId}` | Legacy path has rules; no active writer/schema found | `firestore.rules` |
| `routeSubmissions/{submissionId}` | `submissionId`, `schoolId`, `routeName`, `submittedBy`, `submittedAt`, `rawPolyline` (lat/lng/timestamp), `stops` (name/lat/lng/radiusMeters/sequence/capturedAt), `status`, optional `reviewedBy`, `reviewedAt`, `reviewNotes`, `parentRouteId` | driver submission model/screen, admin review, Functions |

Trip IDs are `${busId}_${YYYYMMDD}_${pickup|drop}` based on client time. Restarting the same type on the same day overwrites the trip document while old attendance subcollections remain. Bus IDs are globally reused by top-level trip attendance despite school-scoped bus storage. There are no separate trip events, immutable boarding logs, device token records, authoritative guardian arrays, notification audit logs, academic-year links or document-storage paths.

Timestamps are inconsistent: most Dart model timestamps are ISO strings from the client; scripts/Functions use Firestore Timestamps; only user-profile parsing normalizes both explicitly. `BusModel` does not expose heartbeat/write timestamps, speed or heading, preventing reliable freshness display in existing consumers.

### Indexes and queries

No `firestore.indexes.json` or index deployment configuration exists. Deployed console-created indexes are unknown.

- Driver submissions use `submittedBy == uid` plus `orderBy(submittedAt descending)` in `DriverRepository.watchDriverSubmissions`; capture and deploy the required composite index.
- Users are filtered by `schoolId + role`; pending submissions by `schoolId + status`. These equality queries may use index merging; validate emulator/deployed requirements rather than inventing existing composites.
- Buses filter by `driverId`, or `status != offline`; students by `busId`; overrides by `parentId` or pending `status`; active trips by `status`. No pagination/retention strategy is implemented.
- `tripAttendanceProvider` executes **unfiltered `collectionGroup('students')`**, then filters document paths locally. This targets both school master students and attendance students. Client filtering does not constrain authorization; the rules do not contain a matching safe recursive collection-group grant. Treat this query as incompatible with the supplied rules until emulator-tested, not as evidence that every such read succeeds.
- `onAttendanceWrite` scans every `buses` document via an Admin SDK collection-group query to rediscover school context, picking the first matching document ID or falling back to `schoolA`.

### Security rules actually present

`firestore.rules` uses rules version 2, default deny, `request.auth.token.schoolId` for school membership and one scalar `request.auth.token.role`, using **`transportAdmin`**, `driver`, `parent`.

| Area | Existing enforcement | Gap/impact |
|---|---|---|
| Schools/config/routes/students/invites | Any same-school authenticated user can read; transportAdmin can write | Parents can read all school students, routes, buses, invites and their contact details, not only their own children's data. No branch scope, field validation or reference validation. |
| Buses | Same-school read; admin write; assigned driver can write existing bus, with a `resource == null` creation branch | Driver updates are not limited to telemetry, assignment is not preserved, and no assigned active-trip check exists. |
| Bus ETAs/alerts | Same-school reads; client writes denied | Server-only writes are good, but parent visibility remains overbroad. |
| Legacy bus attendance | Any same-school driver can write | No assigned-bus/active-trip restriction. |
| Top-level trip attendance | Any authenticated user can read trip and student records; any driver can write | Explicit cross-school disclosure and modification paths; no school/tenant/branch/assignment checks. Rules permit direct reads/writes even though the app's collection-group query has a separate authorization problem. |
| Overrides | Same-school parent may create; same-school admin may update | No own-child/parent UID enforcement, allowed-status restriction, valid-stop/date checks or immutable ownership fields. Parent could create a request with forged ownership/status fields. |
| Route submissions | Driver create checks own `submittedBy` and pending status; admin update checks school | Driver create does not require claimed school to equal submitted school; no schema/route-reference validation or assigned-route restriction. |
| Users | Own profile read; admin can read/write profiles within school constraints | Client onboarding tries to query users and create/update profiles without the needed admin claims. Profile role and actual token authorization can disagree. |

No RTDB rules, Storage rules or rules tests exist. Admin SDK Functions bypass client rules and need their own authorization/data validation.

Additional backend authority risks in `functions/src/index.ts`:

1. `setRoleAndSchool` permits any authenticated caller to assign roles when no `users` document with role `transportAdmin` exists. This global, non-transactional bootstrap is not an ERP-authorized admin bootstrap.
2. It verifies the requested school against the caller when caller is an admin, but does not verify the target user's existing school/ERP membership. It overwrites **all** custom claims with `{role, schoolId}`, losing unrelated ERP claims.
3. `notifyTripDelay` checks driver role and token school but never verifies that the requested bus is assigned to that driver or has an active trip. Input checks are truthiness checks, not schema/range validation.
4. The seed writes the admin role as **`admin`**, while the router/rules/backend accept **`transportAdmin`**; client suffix-based profile corrections do not repair the token claim.

These findings are code-backed; exploit/rules-emulator tests were not executed in Phase 0.

### Cloud Functions inventory

| Export | Trigger | Current behavior and limitations |
|---|---|---|
| `setRoleAndSchool` (`index.ts:12`) | v1 callable | Sets claims and merges user profile. Auth/bootstrap/target-scope/claim-overwrite risks above; not called by Flutter. |
| `onBusLocationUpdate` (`index.ts:104`) | v1 Firestore update on school bus | Ignores unrelated changes; loads config and route; writes ETA for every stop; writes a geofence marker and logs mock push. Offline status deletes ETAs and alerts. No active-trip gate, throttling, passed-stop filtering, concurrency-safe dedupe or actual FCM. |
| `notifyTripDelay` (`index.ts:251`) | v1 callable | Finds school bus and assigned students; logs mock messages and returns success. Driver dialog never invokes it. |
| `onAttendanceWrite` (`index.ts:337`) | v1 Firestore attendance onWrite | Resolves school by global bus scan; reads route/student; logs boarded/deboarded/absent message. No previous-status comparison, event idempotency or actual push; errors are logged/swallowed. |
| `onRouteSubmissionWrite` (`index.ts:499`) | v1 Firestore submission update | On transition to approved, simplifies polyline with Douglas–Peucker epsilon 0.00015 degrees and merges a route. Emits stops without `stopId`/`scheduledTime`, breaking Flutter parsing and ETA document addressing. No schema validation, route version guard or route-change notifications. |

ETA formula implemented in `index.ts` and `eta_helper.ts`:

```text
distanceMeters = Haversine(busPosition, stopPosition), Earth radius 6,371,000 m
speedMetersPerSecond = (configuredAverageSpeedKmh or 20) × 1000 / 3600
etaMinutes = round(distanceMeters / speedMetersPerSecond / 60) + (delayMinutes or 0)
etaTime = Function process local clock + etaMinutes, formatted HH:mm
arrival = distanceMeters <= (configuredGeofenceRadiusMeters or 500)
```

This is straight-line distance, not remaining route length. It ignores actual speed, traffic services, stop order, per-stop `radiusMeters`, stop overrides and stale positions. Time formatting has no school timezone. Only strict `null` coordinates are rejected; missing/invalid numeric values and invalid configuration are not robustly validated. Geofence student lookup filters by stop ID alone, not bus/route. A marker is written before mock dispatch, so it does not establish successful delivery; concurrent invocations can race. Each qualifying bus update loads config/route and writes one ETA per stop, plus geofence work, without a server throttle. This existing write amplification must be accounted for when designing the RTDB/transport-store split.

Notification coverage against the required events:

| Event | Current status |
|---|---|
| `trip_started`, `trip_ended` | MISSING notification triggers |
| `bus_approaching` | PARTIAL distance/geofence computation, STUB delivery |
| `student_boarded`, `student_dropped` | PARTIAL attendance trigger, STUB delivery (`deboarded` is current status name) |
| `trip_delayed` | STUB callable dispatch and disconnected UI |
| `route_changed`, `sos_alert`, `admin_broadcast` | MISSING |

No guardian-token fan-out, `sendEachForMulticast`, invalid-token cleanup, combined child names, event keys, rate limits, retry/delivery audit, Android priority channel, APNs configuration or live-map deep links exist.

## 4. Quality and validation

### Correctness, mock data and user states

1. **Identity/profile drift:** `core/firebase/firebase_providers.dart` attempts missing-profile linking by phone/email, defaults to `schoolA`, and assigns/corrects roles based on phone suffix `11/12/13`. This is not token-backed role assignment. With supplied rules, normal new-user queries/writes are denied; weakening rules would make this heuristic dangerous. Router/profile failures lack a recovery/setup screen.
2. **Invalid promoted stops:** `onRouteSubmissionWrite` drops fields required by `RouteStop.fromJson`; approval can make routes unreadable. Driver amendment sends a submission ID as a route ID, and promotion may target a different route from the intended one.
3. **Wizard data loss/inconsistency:** guided setup uses empty `schoolId` with comments saying repository fills it, but the repository serializes unchanged objects. Capacity is collected but discarded. Revisiting step 0 calls `.set()` with a newly constructed bus, potentially clearing driver/location/delay fields. Multiple write steps are not an all-or-nothing workflow; activation checks only bus/stops, not driver, roster or ERP links.
4. **Trip lifecycle divergence:** Firestore trip creation, bus status and GPS start are separate; local state is marked active before permission/subscription success. Restoring an active trip ID after restart does not restart tracking. Simulation completion calls only notifier `endTrip`, not repository trip completion. Repeated same-day/type starts reuse IDs and retained attendance. `TripState.copyWith` uses `??`, so attempts to clear previous position/times with null do not clear them. The provider dependency graph also watches the entire assigned-bus stream to construct a new `DriverRepository`, which is watched by `tripNotifierProvider`: status/location snapshots can recreate the notifier and cancel its tracking subscriptions. This lifecycle defect is inferred from the provider wiring and needs a focused regression test in Phase 1.
5. **Attendance hazards:** top-level data lacks tenancy; group query is unscoped; `watchTripAttendance()` is an unused empty-stream stub. Bulk boarding passes all students despite the pending count, overwriting absent/completed statuses. Bulk writes are not chunked here, unlike admin roster import. Updates are mutable status records, not immutable boarding events; toggles can retain stale timestamps and repeat notification triggers.
6. **Mock production-facing content:** fixed `schoolA`, `bus_1`, `driver_1`, `student_1`; sample schools/child/plate/rating/speed; `mock_driver_1` and `mock_parent_1`; random route recording; grid-derived stop coordinates; fixed “next stop” distance and unread counts. Demo GPS uses Delhi coordinates while seeded stops use Bengaluru. There is no emulator-only build guard for simulation.
7. **Misleading success:** driver delay dialog does no network work; invite flows only write invite documents but say “dispatched/sent.” No processors deliver or accept invites.
8. **Stop overrides:** the selected date is stored but ignored by approval; default stop changes immediately with no automatic reset. Parent dialog uses the first route and fixed child/original stop.
9. **Loading/error/empty coverage is uneven:** management lists, submissions, fleet lists and ETA list use `AsyncValue.when`; login and several save dialogs have error feedback. Parent bus stream and driver bus/route/attendance streams often use `.value`/`.valueOrNull` with sample/empty fallback, masking permission/network failures. Setup steps 0–2, end-trip and stop bulk/individual callbacks lack consistent busy/error protection. No global Firebase-startup failure screen, retry pattern or stale-location indicator.
10. **Responsive/accessibility limits:** reusable tokens, `Expanded`, scroll views and bounded roster height exist; fixed horizontal controls, narrow text sizes, fixed grids and nested scaffolds need small-screen/text-scale/tablet verification. No viewport, semantics or accessibility tests exist. Native/web rendering was not visually tested during this audit.
11. **Configuration/secrets:** Android Firebase client configuration is checked into the workspace; no private service-account key was found in first-party files. Admin scripts read credentials from `GOOGLE_APPLICATION_CREDENTIALS`/ADC. Scripts have hardcoded demo phone numbers and school records and no comprehensive emulator-only guard; they were not run. `bootstrap_admin.js` checks only an Auth-emulator variable before allowing its emulator path, not Firestore routing as well. There is no documented dev/staging/prod separation.

### Android, iOS, permissions and battery

- `mobile/android/app/src/main/AndroidManifest.xml` contains no app-declared fine/coarse/background location permission, location foreground-service permission/service configuration, notification permission/channel or map key. INTERNET is explicitly present only in debug/profile manifests; check the merged release manifest rather than assuming a dependency grants it.
- `TripNotifier` uses generic Geolocator `LocationSettings(high, distanceFilter: 10)`, not configured `AndroidSettings`/foreground notification or `AppleSettings`. Dart timers are not a background-service implementation. No process-restart, screen-off, low-battery, battery-optimization or GPS-disabled handling is implemented.
- Permission flow checks/request `denied`, but does not separately handle `deniedForever`, service availability or subscription errors. On denial it starts mock simulation; `toggleSimulation(true)` returns early because trip state is already active, so simulated coordinates can be written while simulation is not indicated as enabled.
- Default write threshold is 100 m, heartbeat 120 seconds, stationary threshold 3 minutes, with a 15-second timer. Driver config default geofence is 100 m versus server default 500 m; the driver config geofence value is not used for live stop progression. Movement thresholding reduces writes but is not battery/background compliance.
- `mobile/ios/Runner/Info.plist` has no location usage descriptions or `UIBackgroundModes`; no push entitlement/remote-notification setup or Firebase plist is present. `AppDelegate.swift` only registers plugins.
- No Play Store/App Store location-disclosure/compliance notes or release checklist. No physical-device tests establish delivery, background reliability or power usage.

### Flutter analysis — executed

Working directory: `mobile/`. Command: **`flutter analyze --no-pub`**. `--no-pub` preserves the existing dependency lock/resolution for this read-only audit. Initial SDK access failed inside the workspace sandbox because Flutter updates its external `bin/cache/engine.stamp`; rerunning with SDK-cache access succeeded in executing analysis.

Result: **exit 1**, **52 issues: 0 errors, 2 warnings, 50 infos**, analyzer reported 19.3 seconds. This is not a clean analyzer result.

| Finding | Count | Evidence |
|---|---:|---|
| `unused_import` (warning) | 2 | `admin_dashboard_screen.dart:19` (route submission model), `guided_creation_flow_screen.dart:2` (`dart:convert`) |
| `deprecated_member_use` | 28 | Theme `background/onBackground/surfaceVariant`; screen `withOpacity`, form `value`, switch `activeColor` |
| `use_build_context_synchronously` | 11 | Guided setup lines 195, 198, 200, 702, 708, 884, 999, 1006; driver home lines 81, 88, 101 |
| `unnecessary_underscores` | 6 | Guided-flow provider line 42; admin dashboard lines 50, 55, 60, 538, 606 |
| `provide_deprecation_message` | 1 | `driver/presentation/attendance_providers.dart:162` |
| `deprecated_member_use_from_same_package` | 4 | `test/widget_test.dart:92,139,194,242`, legacy attendance provider alias |

No lint fixes or dependency upgrades were applied.

### Flutter tests — executed

Working directory: `mobile/`. Command: **`flutter test --no-pub --reporter expanded`**.

Result: **exit 0; all 4 tests passed** (runner reported 2 seconds):

```text
GoRouter redirects unauthenticated user to /login
GoRouter redirects driver to /driver home screen
GoRouter redirects admin to /admin dashboard
GoRouter redirects parent to /parent home screen
00:02 +4: All tests passed!
```

`mobile/test/widget_test.dart` overrides providers with fake repositories/streams and checks visible text/images. Some expectations assert the sample plate/child; these tests preserve prototype presentation rather than validating live role authorization. `mobile/ios/RunnerTests/RunnerTests.swift` contains one empty `testExample` placeholder, not executed here.

Missing tests: ETA/geofence/dedupe unit tests, repository/claims tests, Firestore/RTDB/Storage rules tests, Cloud Functions emulator tests, route schema compatibility tests, trip lifecycle integration test, offline recovery, background GPS, FCM/deep-link and multi-child coverage. No first-party CI workflow was found.

### Functions validation

`./node_modules/.bin/tsc --noEmit` in `functions/` **passed (exit 0, no diagnostics)** using the existing TypeScript installation. This validates type checking only, not backend correctness or compatibility with the declared deployment runtime.

`npm run lint` in `functions/` **fails with exit 127: `sh: tslint: command not found`**. TSLint is neither installed in `.bin` nor declared in `package.json`; `firebase.json` invokes this lint script before deployment. No `npm test` script or backend tests exist. No generated JS was rebuilt during the audit.

### Emulator and demo readiness

`firebase.json` configures Auth 9099, Functions 5001, Firestore 8080, Emulator UI and single-project mode. RTDB and Storage emulators are missing; Flutter contains no `useAuthEmulator`/`useFirestoreEmulator` wiring. `seed_phone_users.js` seeds one school, one route with three stops, one bus, one student and three role accounts, not the requested one tenant/two branches/three routes/40 students/three drivers. Its admin role is inconsistent with the app. Existing UI simulation is neither a deterministic recorded-route replay script nor isolated from live data.

## 5. Prioritized gaps against Phase 1

Priorities describe future work; none of these changes were implemented in Phase 0.

### P0 — block ERP integration or real transport use

1. **Replace insecure/misaligned identity and tenancy boundary (M1–M2).** Remove suffix-based role logic and sample scope fallbacks from operational paths; use VidyaNexus token claims and host auth/tenant adapter. Preserve unrelated claims. Lock down bootstrap and target-user administration. Add tenant/branch scope to every record and enforce own-child/assigned-active-trip/admin scope with negative rules tests. Evidence: Firebase providers, `firestore.rules`, `setRoleAndSchool`.
2. **Establish ERP ownership and migration contract (M1–M2).** Match the ERP Firebase project/Auth, use Data Connect reads for masters, replace local student/guardian creation with ERP references + derived snapshots, and define authorized `StudentTransport` schema/connectors/migrations. No Data Connect files or ERP schema are present. Do not deploy against an assumed project/schema.
3. **Repair data contracts and trip integrity (M1–M4).** Preserve stop IDs/times during promotion, correct route amendment linkage, stop empty scope writes, and avoid overwriting operational bus state. Introduce unique trips, guarded transitions, consistent time semantics, idempotent attendance and resumable tracking. Evidence: route promotion/parser, guided setup, driver repository/notifier.
4. **Make real GPS and permissions reliable (M4).** Configure Android/iOS permission/background paths, denied/GPS-off states and durable lifecycle; never silently replace real telemetry with simulation. Move ephemeral positions to the planned tenant-scoped RTDB path. Evidence: manifests, Info.plist, driver providers.
5. **Replace mock messaging with verifiable delivery (M6).** Implement all nine required events, guardian/token fan-out, invalid-token cleanup, multi-child dedupe, rate limits, idempotency, audit log, server ETA/geofence throttling, deep links and platform notification handling. Current code logs success without sending.
6. **Make parent tracking identify actual children and buses (M5).** Remove fixed student/bus selection; enforce guardian relationships, show real map/current trip/attendance/freshness. Own-child authorization must precede displaying live data.
7. **Restore verification and deploy prerequisites (M1/M7).** Resolve 52 analyzer findings; repair Functions lint, document toolchain/runtime, add schema/rules/lifecycle tests and full emulator wiring. Four passing UI tests are insufficient for student transport.

### P1 — required functional completeness and operational hardening

1. Extract `packages/stopiq_transport` with host auth/tenant/ERP interfaces and standalone driver entry point; preserve Riverpod, go_router and existing design tokens (M1).
2. Document storage choice, named Firestore database if applicable, RTDB and Storage security/indexes/retention; add device tokens, trip events, boarding/notification logs and document uploads (M2).
3. Build actual geographic route/fleet/parent maps; real route recording, ordered stops with pickup/drop schedules and safe approval/versioning (M3–M5).
4. Complete vehicle capacity/documents, drivers via ERP staff/phone linkage, delivered/accepted invitations, validated bus/driver assignment and ERP class-list bulk student assignment (M3).
5. Implement driver next-stop/skip-stop, SOS and incident response, QR/NFC-ready attendance interface, offline outbox/replay, battery/GPS warnings and correct bulk attendance (M4).
6. Implement parent boarding/drop confirmation, multi-child selection, history, persisted mute/quiet hours and English/Kannada localization (M5).
7. Implement event-driven master-data synchronization plus nightly reconciliation, deletion/guardian-change handling, retry/version consistency and ERP transport-link reconciliation (M2).
8. Complete delay/incident dashboard, templates/broadcast, trip history, attendance/distance/delay CSV/PDF reports, Storage outputs and durable audit retention (M3/M6/M7).
9. Provide deterministic emulator seed and GPS replay script for the exact requested dataset; test offline recovery and FCM handling separately from mock UI (M7).

### P2 — release polish and maintainability

1. Remove dead/unwired sheets/providers and presentation-only mock claims after migrating working behavior; consolidate Firebase access behind repositories.
2. Add systematic retry/error/empty/loading/stale states and responsive/accessibility verification; remove misleading static badges/speeds/success messages.
3. Pin reproducible toolchains/dependencies, review the auth-web override, separate environment configuration, configure release signing and verify native/web builds.
4. Supply `ARCHITECTURE.md`, `INTEGRATION.md`, `RUNBOOK.md`, `DECISIONS.md`, changelog, incident/monitoring guidance, store-review location disclosures and release checklist. These were absent at audit time.

## 6. VidyaNexus integration readiness

| Topic | Current StopIQ assumption | Required change / missing evidence |
|---|---|---|
| School/tenant/branch | One scalar `schoolId` on user and nested paths; many `schoolA` fallbacks; no branch or tenant model | Host supplies authorized tenant/branch context from claims; server derives and validates scope. Do not infer that a school equals a tenant. |
| Identity and roles | Separate Firestore user profile controls UI role; claims use scalar `role`; seeding creates Auth users and may overwrite claims | Reuse the ERP Firebase Auth identity and actual role/tenant guard. Add transport roles without erasing ERP claims. `transportAdmin` must be deliberately mapped to contract `transport_admin`. |
| Students | Manually entered/CSV-created Firestore master records, generated IDs, one parent | ERP Data Connect is authoritative; transport stores ERP `studentId` plus derived display/class/branch/guardian/route/stop/photo snapshot, not a new master identity. |
| Guardians | Single `parentId`, sometimes an invented ID; no authoritative guardian relationship lookup | Resolve ERP guardian UIDs, support multiple guardians/children, promptly revoke access when relationships change. |
| Classes/academic year | Not modeled; grade/section text is static | Read ERP classes/year; scope assignments and reports to the correct academic year. |
| Transport link | Bus/default stop held in local student document only | Minimal Data Connect `StudentTransport(studentId, tenantId, branchId, routeId, pickupStopId, dropStopId, academicYearId, status)` with role-guarded connectors and migration notes; no unrelated ERP table writes. |
| Synchronization | None | Define an actual ERP change publication mechanism plus scheduled reconciliation; no existing trigger/event contract is supplied here. Do not assume PostgreSQL changes emit Firestore triggers. |
| Storage | Default Firestore for all records and GPS; no RTDB/Storage use | Design transient positions in RTDB and durable transport store under agreed ERP policy; enforce cross-store membership/active-trip consistency and retention. |
| Embeddability | App-level Firebase initialization, root ProviderScope, app router and global theme state | Extract feature package + thin adapter; allow host initialization/auth/navigation; separate standalone driver entry point/configuration. |
| Operational bootstrap | Demo seed writes school/student/user master records | Emulator-only demo fixtures; production consumes ERP masters and provisions transport links through authorized workflows. |

**Readiness verdict: not integration-ready.** The repository provides reusable UI, Riverpod wiring, repository/model patterns, CRUD forms, attendance interactions and ETA math, but not the security/data contracts needed to mount it safely in VidyaNexus.

No irreversible transport-storage choice is made by this audit. Before Phase 1 storage implementation, inspect VidyaNexus's actual Firebase project, Data Connect schema/connectors, custom claims/guard code and whether its “no Firestore” restriction applies to this transport-owned store. If it does, the contract requires surfacing the Firestore-vs-PostgreSQL decision before choosing. Existing Firestore usage is an observation, not approval to adopt it for the target. No additional input is needed to complete Phase 0.

## 7. Phase boundary

The requested next action is to review this audit. **Stop here: do not start M1 or any Phase 1 source changes in this turn.** No milestones were committed because Phase 0 requested only the audit and the supplied workspace is not a Git checkout. Existing source behavior remains unchanged.

Final integrity check: all 204 pre-existing files in the fingerprint inventory (excluding dependency/generated-cache directories) matched their initial hashes; the only new file outside those directories was `docs/STOPIQ_STATUS.md`. Flutter analysis/test caches are not treated as source changes. No seed, bootstrap, deployment or Phase 1 implementation command was run.
