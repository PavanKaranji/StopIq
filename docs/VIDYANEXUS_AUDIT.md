# VidyaNexus integration audit — Phase A

Date: **4 December 2026, Asia/Kolkata**. Decision: **do not apply the existing Data Connect kit to this ERP; propose a Neon API integration instead. Phase B has not started.**

## Scope, provenance and safety

Audited local repositories: `/Users/pavankaranji/dev/StopIq` at `e217bfc5dbbe8785c48764b962ddc1432bb482cc`, and `/Users/pavankaranji/dev/VidyaNexusTheApp` at `3b4df268005a1f230ba06af9d5e322300917ddd6`. Both initially had clean worktrees on `main`. The local ERP `origin/main` reference equals HEAD; no fetch or GitHub request was made, so this verifies the local tracking reference, not current remote state. Created **stopiq-integration** in both before this document was written. No source, dependency, configuration or ERP file was edited. The requested branches and this audit are the only Phase A write exceptions.

Only filesystem/Git inspection was performed. No project code, app, tests, installer, migration, seed, dependency installer, Firebase CLI or deployment command was executed. No HTTP/cloud/DB connection, real push, Resend email or credentials lookup was performed. No private `.env` or credential contents were needed. Configuration examples and public project identifiers were inspected. This is source evidence, not certification of a running deployment or live database contents.

Below, `V:` means VidyaNexusTheApp and `S:` means StopIq. Paths and line references identify the inspected revisions; proposed paths/APIs are explicitly labelled. The older `V:docs/architecture.md` describes Firebase Auth/Data Connect/Storage and is **stale** relative to executable entrypoints and the newer migration/deployment documents.

## 1. Actual architecture and master-data ownership

Recent history is decisive: `517bd53` migrated web/mobile to Neon and JWT; `4815910` prepared Render/Vercel/Resend/TLS; `0a731a6` added branch onboarding; `3b4df26` added scoped audited invitation resends. This is not a Firebase Data Connect master-data application anymore.

| Component | Current source-backed runtime / deployment target | Evidence and boundary |
|---|---|---|
| Web admin | React 18 + Vite static build; Vercel target, root `web`, output `dist`; calls HTTPS Neon API | `V:web/package.json`, `web/vercel.json`, `web/api-config.mjs`, `docs/render-vercel-deployment.md`. Vercel is not the SQL backend. Actual deployed URL/status is unverified. |
| ERP API | CommonJS Express process `server/neon-api/src/index.js`, started by root `npm run neon-api:start`; documented paid, single-instance Render Node service | `V:package.json`, `server/neon-api/src/{index,app,deployment_config}.js`. Root-directory install, Node 24.13.0; no active Nest/Prisma entrypoint. `server/src`/`server/dist` artifacts do not establish runtime use. |
| ERP data | Neon PostgreSQL through `pg`; pooled `DATABASE_URL` for API, direct `DATABASE_URL_DIRECT` for migrations; verified TLS | `V:server/neon-api/src/{db,database_config}.js`, migrations 001–019, `scripts/apply-neon-migrations.mjs`. No database connection was made; actual host/database/branch and applied migration state remain unverified. |
| Auth | Neon users/password hashes and sessions; API-issued HMAC JWT access tokens + rotating refresh tokens | `V:server/neon-api/src/{auth,auth_service,auth_store,passwords}.js`, migration 003. Clients no longer use Firebase Auth for ERP login. |
| Email | Render API invokes Resend for setup/reset email; verified sender domain expected | `V:server/neon-api/src/password_email.js`, `setup_invitations.js`, migration 019. Not an ERP database or general StopIQ push pipeline. Resend configuration/delivery is unverified. |
| Files | Payment-proof and learning-resource metadata in Neon; bytes on authenticated API filesystem routes | `V:server/neon-api/src/{payment_proof_storage,learning_resources}.js`, migrations 004/018. Deployment specifies `/var/data/payment-proofs` and `/var/data/learning-resources` on Render disk; not Firebase Storage in the current path. Disk migration/backup not verified. |
| Notifications | Neon inbox/devices/delivery outbox; API-process worker polls every 5 seconds when enabled, using Firebase Admin Messaging | `V:server/neon-api/src/{notifications,notification_routes,notification_worker}.js`, migration 015. `FCM_ENABLED=false` is documented initial configuration; actual setting unknown. No current Cloud Scheduler requirement for this worker. |
| Flutter ERP | Provider/ChangeNotifier UI; HTTP Neon API, secure refresh-token storage; optional Firebase Core/Messaging | `V:mobile/lib/main.dart`, `services/neon_api.dart`, `services/notification_service/fcm_service.dart`, `mobile/pubspec.yaml`. A filename containing `firebase_service` does not mean Firebase authentication. |
| Retired Firebase surface | `firebase.json` is `{}`; both `functions/index.js` and `functions-fcm/index.js` throw retirement errors | `V:docs/dataconnect-deploy.md` explicitly retires Auth/Data Connect/Storage/Functions deployment. SQL guard modules under `functions/` are still imported by the active API; do not delete or overwrite that directory. |

### Master-data read/write map

All following tables are in Neon `public`, defined by `V:server/neon-api/migrations/001_initial_schema.sql` and subsequent migrations. UUIDs are the actual master identifiers. REST responses usually expose camelCase aliases; SQL uses snake_case.

| Domain | Tables / identity | Reads | Writes / guards |
|---|---|---|---|
| Tenant | `organizations.id`; there is no canonical `tenants` table in this path | `/api/platform/organizations`; active-state joins in caller context | `CreateOrganization`, `UpdateOrganizationStatus` through `/api/guarded-mutation`; platform-only guard |
| Branch | `branches.id`, `organization_id`, `name`, active state from migration 005 | Platform branch lists; branch-scoped school setup/dashboard | `CreateBranch`, `UpdateBranchStatus`; platform scope; dependent operations derive organization from branch |
| Student | `students.id`, organization/branch/class UUIDs, nullable `parent_id`, `name`, `status` | `/api/school/branches/:branchId/students`; `/api/mobile/workspace` and linked-child routes | `CreateStudent`, `UpdateStudent`, promotion/transfer/passout SQL guards; branch/class membership checks |
| Guardian | Login identity is `users.id`; `students.parent_id` references **users.id**, not `parents.id`; separate `parents` profile table also exists | Student/user join and mobile `childContext`; linked children may span branches | Student create/update sets `parent_id`; user onboarding and activation separate. No active multi-guardian junction table was found. Names/phone/email are not authorization relationships. |
| Staff | `users` plus `staff.user_id` and `teachers` profiles/assignment tables | `/api/school/branches/:branchId/staff` returns users and staff/profile data | `CreateUser`, `UpdateUser`, `DeactivateUser`, `CreateStaffRecord`, `UpdateStaffRecord`; branch-manager guards |
| Class | `classes.id`, `organization_id`, `branch_id`, `academic_year_id`, `grade`, `section` | School setup/academic-setup and authorized mobile workspace | `CreateClass`, assignment operations; principal-of-branch guard |
| Academic year | `academic_years.id`, organization/branch, name/dates, `is_active` | `/api/school/branches/:branchId/academic-years`, setup | `CreateAcademicYear`; principal guard. Branch has no scalar `academicYearId`. The inspected active-year index is non-unique; do not assume exactly one active year. |

References: `V:server/neon-api/src/school_routes.js:14,216,295,402,960,1023,1091`; `mobile_routes.js:12`; `platform_routes.js:8`; `guarded_mutations.js:8,108`; `V:functions/guarded_setup.js:72,95,959,1109,1127`.

### Firebase projects and services actually evidenced

- ERP `.firebaserc` and Android `google-services.json` name **vidya-nexus-dev**; Android public bucket identifier is `vidya-nexus-dev.firebasestorage.app`. These are checked-in configuration, not proof it is disposable or that the bucket is currently used. Treat it as protected until its owner classifies it.
- Current API FCM project is selected by `FCM_PROJECT_ID` plus ADC. Its deployed value is unknown. Mobile Android native config points at the project above; web FCM requires separate `FCM_*` definitions. `mobile/lib/firebase_options.dart` is explicitly a throwing mock; no real iOS Firebase configuration was established by this audit.
- Retained Data Connect YAML names service `vidya-nexus-dev-3-service`, database `vidya-nexus-dev-3-database`, Cloud SQL instance `vidya-nexus-dev-3-instance`, region `us-east4`. These resource names are **not evidence of a third Firebase project** or a live service. The current API does not read/write this connector.
- StopIQ defaults to **stop-iq** in `S:.firebaserc`; local emulator scripts explicitly use **demo-stopiq**. The active StopIQ architecture needs Auth, named Firestore `transport`, RTDB, Storage, Functions, Pub/Sub/Scheduler, App Check and FCM. Actual cloud provisioning is unverified.
- No active ERP Firestore/RTDB master-data calls or Firebase custom-claims writer were found in the executable Neon API path. Historical rules/configuration remain on disk; their deployed state is unknown.

## 2. Auth, tenancy and role integration

### Existing authority

`V:server/neon-api/src/auth_service.js:8` accepts `platform_admin`, `super_admin`, `administrator`, `principal`, `accountant`, `teacher`, `parent`, `maintenance`, `lab_instructor`, `librarian`. `admin` is expressly disallowed by migration 006. Mobile login allows only teacher/principal/parent; web login blocks teacher/parent. JWT `sub` is Neon user UUID and `sid` is a session ID; issuer/audience are `vidya-nexus-api`/`vidya-nexus`. JWTs do **not** carry Firebase transport claims or authoritative ERP roles.

`verifyAccessToken` verifies the ERP JWT; `loadCallerContext` reloads user role, organization/branch and active flags from SQL. Existing helpers are `normalizeRole`, `isPlatformRole`, `requirePlatformCaller`, `requireSchoolBranchReader`/`requireBranchReadAccess`, and SQL guard helpers `sameBranch`, `platformOnly`, `principalForBranch`, `branchManager`, `attendanceManager`, `safeManagedRole`, `assertSameBranch`. Platform admins are intentionally denied school operational reads by `requireSchoolBranchReader`; do not equate a platform role with a transport-wide superuser.

Parent scope must follow `mobile_routes.js:childContext`, which proves `students.parent_id == caller.id` and derives the child's branch/organization. A parent's own `users.branch_id` is not a complete list of all children's branches. StopIQ currently has one tenant/branch/role per TenantContext. Cross-branch siblings and simultaneous staff/parent roles require an explicit scope-selection/session design, not a global rewrite of claims every time a tab changes.

### What must change, if approved in Phase B

**Recommended: keep existing ERP role values unchanged.** Add an isolated transport membership/capability model, e.g. proposed `stopiq_transport_memberships(user_id, organization_id, branch_id, role, active, version)`. Derive parent access from the validated child relationship; explicitly grant transport_admin to approved branch staff and driver to approved personnel. Do not grant all accountants/principals transport access implicitly. Driver-only onboarding needs a decision: a transport-only identity, or an additional ERP login role with deliberate mobile/web access rules.

A proposed transport-only session exchange must validate the ERP JWT **and current session/revocation chain**, active user/organization/branch, membership and linked child scope, then mint a Firebase custom token for the isolated transport project. Use deterministic Firebase UID such as `vn_<Neon-user-UUID>` (with a collision-reviewed existing-user mapping); never assume nullable historical `users.firebase_uid` exists or matches. Set nested `transport:{tenantId:organizationId,branchId,role,guardianOf}` authority server-side; hints must not replace snapshot relationship authorization. Use strict StopIQ claim rules. No such exchange exists today.

The old `S:integrations/vidyanexus/claims/transport-claims.ts` is only a helper for an already-provisioned Firebase Auth user; it does not validate Neon JWTs, create identities, check SQL sessions or implement revocation propagation. Current generic ERP reads reload user state but do not generally query `auth_sessions` in `loadCallerContext`; the new bridge must not confuse a valid unexpired JWT with a live session. Logout/deactivation/membership changes must revoke transport refresh tokens, deny cached-token RTDB/Firestore writes and remove active grants. Outage behavior must fail closed for new grants and have an agreed revocation SLA for existing ones.

If you instead choose new primary ERP roles, review **all** these places together:

| Location | Required review / breakage |
|---|---|
| `V:server/neon-api/src/auth_service.js` | ALLOWED_USER_ROLES and client login allowlists otherwise reject driver/transport_admin; do not open parent web access unintentionally |
| `V:functions/guarded_setup.js` | USER_ROLES, safeManagedRole, branch-manager assignment permissions and onboarding role restrictions; no broad grant to fee/academic guards |
| `V:server/neon-api/src/{school_routes,mobile_routes,setup_invitations}.js` | School read/mobile workspace/invitation allowed roles are explicit; expand transport routes separately |
| `V:web/src/auth/{roles,ProtectedRoute,AuthProvider}.tsx/ts` | Role union, permissions, route menus and fallback mappings; unknown roles currently map to parent |
| `V:mobile/lib/models/user_role.dart` and login/router code | Enum, labels, API mapping and routes; unknown roles currently default to parent, which is unsuitable for new transport authority |
| `S:functions/src/{claims,transport}.ts`, shared TenantContext and strict rules | Keep canonical three transport roles and organization→tenant mapping; never pass an ERP JWT as a Firebase ID token |

No role addition or auth change was made in Phase A.

## 3. Gateway mapping, mismatches and recommended approach

Contract inspected: `S:functions/src/erp/gateway.ts`, `erp/contract.ts`, `erp/sync.ts`; four read methods below. The shape is usable as a normalization boundary, but the current DataConnectErpGateway/executor is the wrong production implementation for this ERP.

| StopIQ operation | Real ERP source/API | Required normalization and missing capability |
|---|---|---|
| `getStudentsByBranch(scope,cursor)` | `students` joined to `classes`; existing GET `/api/school/branches/:branchId/students?limit=100&offset=0` | `id→studentId`, `organizationId→tenantId`, `name→displayName`, `classId`; status→explicit active boolean. Existing API is name-ordered offset pagination (limit up to 2,000), not exclusive UUID keyset pagination. It exposes unnecessary sensitive fields and language data. Add a narrow integration read with `ORDER BY s.id`, optional `id > cursor::uuid`, limit 100, organization+branch predicates and current-year semantics. `photoUrl` and integer revision are absent; transport link is absent. |
| `getGuardiansForStudent(scope,studentId)` | `students.parent_id → users.id`, with active user/branch/organization and role verification; mobile linked-child query demonstrates policy | Returns 0/1 linked guardian today, not a studentGuardians relation. Convert validated Neon identity through the transport Firebase UID mapping. Nullable firebase_uid is not safe. No dedicated service-authorized guardian endpoint exists. Support for multiple guardians needs a separate product/schema decision; do not infer it from father/mother contact strings. |
| `getBranch(scope)` | `branches` + `organizations`, then branch/organization-scoped `academic_years` | `id→branchId`, organization→tenant, name; derive a single configured active academic year, failing on zero/multiple rather than choosing an arbitrary row. No branch revision counter. Platform lists and school academic-years endpoints have different role boundaries and are not a ready service API. |
| `getClassList(scope)` | `classes`; existing school setup/academic-setup and mobile workspace | `id→classId`, organization→tenant, `name` formatted from grade/section. Scope to agreed active academic year. Existing setup pagination/limits and mobile teacher subsets cannot represent the full branch contract automatically. No standalone complete service-authorized class-list endpoint. |

Additional concrete mismatches that block drop-in use:

1. ERP UUID identifiers vs Data Connect patch String IDs and assumed tenant fields; map organization deliberately, retain UUID validation in API/SQL and transport string validation at the boundary.
2. Retired Data Connect runtime and Firebase Auth vs active Neon/JWT; no `StopIQGet*` deployed connector operations or machine-auth integration endpoint exists.
3. `revision` is required for both student and branch; `ErpSyncService` re-reads branch revision to detect a torn snapshot (`erp/sync.ts:182`). Constant zero or timestamps copied without transactional versioning would defeat that guard. Proposed additive branch-version/outbox tables must advance in the same transaction for student/class/year/guardian/membership/link changes, or provide a stable snapshot token and adapt the contract explicitly.
4. No student photo field in the inspected schema/API. Use documented null until an authorized source is added; do not scrape attachments or invent URLs.
5. Current-year classes and student status need explicit policy for promoted/transferred/passed-out students and inactive parents. Existing student listing does not filter active status/current year.
6. A single `parent_id` is not the assumed active guardian-junction relation; old Firebase UID may be absent. Parent child access can span branches, while StopIQ context is singular.
7. Existing REST responses are `{students,studentLanguageSelections}` and setup aggregates, not `{students,nextCursor}`/normalized classes. Do not forward Aadhaar, DOB, religion, parent contacts or unrelated records into transport snapshots.
8. StudentTransport route/pickup/drop/year/status fields do not exist in the Neon schema. External route/stop IDs cannot have normal SQL foreign keys to Firestore; define validation/version handling across stores.
9. M5 also needs staff reads and idempotent batch StudentTransport assignment (`S:functions/src/operations/erp.ts`). The current ERP staff endpoint lacks transport Firebase UID mapping/keyset response; no StopIQAssignStudentTransportBatch API, command journal or transport authorization exists.
10. No ERP transport change publisher, Pub/Sub IAM integration, outbox relay or deletion/relationship-revocation event contract exists. SQL changes must emit durable scoped events; direct fire-and-forget webhooks can lose updates. Nightly reconciliation remains a recovery mechanism, not a replacement for timely revocation.

### Verdict on integrations/vidyanexus

**Approach should change for this repo. Do not run install.mjs --apply.** It would add connector files to a retired service, append an unconstrained String-reference table, and place TypeScript claims code under `functions/src` despite the active CommonJS API living elsewhere. No active compile/deploy path wires these additions. The eight-field StudentTransport business concept and gateway contract remain useful; the Data Connect implementation and host merge guide are not applicable as written.

Least invasive proposal: keep ERP masters in Neon; add a `NeonApiErpGateway` in StopIQ and narrow, service-authenticated `/api/integrations/stopiq/v1/...` reads in the Render API, plus a guarded assignment endpoint. Proposed additive Neon table `stopiq_student_transport` should have organization/branch/student/year UUID references, text route/pickup/drop IDs, constrained status, unique student+academic-year assignment (plus explicit AM/PM policy if needed), and transactional scope checks. Require composite relationship checks, not independent foreign keys that allow mixed branches. Add command-id uniqueness and an outbox/version record in the same transaction. Proposed migration `020_stopiq_transport.sql` is only a placeholder after current 019; re-check head before choosing a migration number. Do not regenerate/reapply 001 from historical GraphQL.

| Option | Trade-offs / recommendation |
|---|---|
| Neon API reads + durable outbox/webhook into StopIQ Functions | **Recommended.** Preserves ERP SQL authority/guards and StopIQ runtime. Adds bounded service auth, normalization, event replay and drift tests. Expose only whitelisted transport fields; authenticate both service and exact scope. No direct broad Neon credential in StopIQ. |
| Reintroduce Data Connect connectors for ERP | High risk: second access/auth/control plane over a migrated application; schema/type/relationship and hosting assumptions are wrong. Would need a separately approved architecture change, not a connector-name substitution. |
| Shared Firebase Auth as ERP login replacement | High risk: reverses Neon/JWT migration, password/session/onboarding/Resend behavior and clients. Not recommended. A transport-only Firebase token exchange is complementary to the API approach, not an ERP auth replacement. |
| Separate StopIQ app initially; embedded package later | Recommended rollout boundary. Avoids immediate Flutter dependency, FCM-handler and environment collisions. Requires intentional transport login/handoff and user experience. An adapter alone cannot authorize Firebase SDK calls without a Firebase session. |

This supersedes the earlier *assumption* behind D1/D4, but does not edit DECISIONS.md or authorize implementation. User decision required: Neon remains ERP authority, with the link implemented via its API/SQL rather than the old Data Connect patch.

## 4. Collisions and merge/prefix strategy

| Surface | Observed collision or uncertainty | Proposed containment |
|---|---|---|
| Firebase deployment config | ERP `firebase.json={}`; StopIQ includes default Firestore deny rules, named database, Functions, whole RTDB/Storage rules. Copying it would create a new deployment surface and could replace project-level policies. | Keep repositories/configs independent; explicit isolated project allowlist. Never copy `.firebaserc` or deploy root configs into the ERP project. |
| Firestore | ERP tracked rules deny every database/path. StopIQ operational paths are under `tenants/T/branches/B` in named `transport`, plus server-only sync roots. No ERP Firestore index manifest was tracked. | Named database only; omit StopIQ `(default)` deny deployment from any future shared-project plan. Preserve ERP default policies; inspect deployed state later under separate authorization. |
| RTDB | No ERP RTDB rule file/config found. StopIQ has `/liveTrips/T/trip`, grant/position/eta/breadcrumb rules and branch/status/capturedAt indexes. Missing repo configuration does not prove empty cloud RTDB. | Dedicated transport RTDB instance in isolated project preferred; if ever shared, explicit disjoint root and union reviewed indexes, no blanket rule replacement. |
| Storage | ERP historical `/fee-payment-proofs/...` rules vs StopIQ `/tenants/T/branches/B/vehicleDocuments/...`; both end in deny-all. Current ERP bytes are on Render disk. | Dedicated transport bucket/project. If later sharing, combine authorized subtrees in one ruleset and preserve existing object paths; do not resurrect historical Firebase upload flows implicitly. |
| Functions | ERP `functions` and `functions-fcm` entrypoints throw; **shared SQL guards under functions remain active imports**. StopIQ has generic exports such as startTrip/endTrip/markAttendance and prefixed operations. Actual deployed legacy Functions inventory unknown. | Never overwrite ERP `functions/`. Keep StopIQ source/codebase separate (proposed `stopiq-transport`). Codebase labels alone do not rename exported function IDs; use a reviewed `stopiq` export prefix if sharing a project, updating every client, trigger, script and monitoring reference together. |
| Jobs/topics | StopIQ reconcileErpNightly 02:00, transportNightly 03:15, notificationMaintenance every minute; ERP notification polling every 5 seconds in Render process. Topics `vidyanexus-erp-changes`, `stopiq-notifications`. | Dedicated projects avoid ID collisions. For future sharing use `stopiq-erp-changes-v1`, `stopiq-notifications-v1`, explicit timezone/region and stopiq-prefixed job/export IDs. Do not run two push owners for the same event/token. |
| SQL/indexes | ERP migrations 001–019 and numerous SQL indexes are unrelated to Firestore indexes. | Add next numbered migration, namespaced `stopiq_*` tables/indexes/constraints/outbox; preserve old migration history. No schema regeneration or master-table replacement. |
| Notification client | ERP and StopIQ both register FirebaseMessaging background/foreground/opened handlers; StopIQ messaging getter uses the default Firebase app despite other injectable providers. | One host-owned dispatcher with explicit payload namespace/version and one token lifecycle; test terminated launch and account switching. A secondary FirebaseApp alone does not solve FCM project/token ownership. |
| Env/session/runtime | ERP mobile APP_ENV uses development/production; StopIQ uses dev/staging/prod. Default Firebase app, go_router, background isolates and logout ownership differ. | Namespace module build settings or supply explicit adapters before embedding; prevent one global APP_ENV from silently selecting wrong endpoints. Keep driver app separate first. |

No direct live function-name/index collision can be certified without a later authorized cloud inventory. Local retired entrypoints are not proof of deletion from Firebase.

## 5. Dependency conflicts and exact alignment proposals

These are manifest/lockfile observations, **not a new dependency audit or resolver run**. No packages were installed or lockfiles changed.

| Dependency / platform | StopIQ resolved state | VidyaNexus resolved state | Proposal |
|---|---|---|---|
| Dart/Flutter | manifests require Dart ^3.10.7; locks require Flutter >=3.38.4 | manifest Dart ^3.7.2; lock requires Dart >=3.9.0, Flutter >=3.35.0 | For eventual common build, baseline Flutter 3.38.4 / Dart 3.10.7, then verify actual toolchain and host localization before pinning CI. Separate apps may retain their current SDKs. |
| Firebase Core / Messaging | 3.14.0 / 15.2.7, exact pins | 4.6.0 / 16.1.3 | **No common resolution as written.** Keep separate app lock graphs for first integration. Do not use dependency_overrides. |
| Other StopIQ FlutterFire | Auth 5.6.0, AppCheck 0.3.2+7, Firestore 5.6.9, Functions 5.5.2, RTDB 11.3.7, Storage 12.4.7 | Not active ERP Flutter dependencies | These must move as one compatible family if upgrading StopIQ for embedding; ERP Firebase presence is only Core/Messaging today. |
| go_router | app lock 17.3.0, package lock 17.5.0; package constraint ^17.3.0 | 14.8.1, constraint ^14.2.0 | If embedding, proposed common exact 17.5.0 with explicit host router migration/tests; normalize StopIQ lock discrepancy. No resolver intersection currently. |
| google_fonts | app 8.2.0, package 8.2.1; ^8.1.0 | 6.3.0; ^6.1.0 | Proposed common exact 8.2.1 for embedding; visual/text regression required. |
| State libraries | flutter_riverpod 2.6.1 | provider 6.1.5+1 | Coexist via a nested ProviderScope under host Provider; preserve both existing state choices, do not rewrite ERP or replace Riverpod. |
| Shared utilities | file_picker 8.3.7; shared_preferences 2.5.5 | Same versions | Keep exact 8.3.7 / 2.5.5. ERP intl 0.20.2 remains with Flutter localization; no direct StopIQ intl pin conflict found. |
| Node runtimes | Functions engine 22 | Render documented Node 24.13.0; Vercel Node 24.x | Keep isolated runtime roots: Node 22 Functions, Node 24.13.0 API/web CI. Do not place both under a single runtime/package lock. |
| Admin / Functions SDK | 14.5.1 / 7.4.0; CLI 15.37.0; client test SDK 12.19.0 | Active API Admin 13.10.0, no active Functions SDK; retired functions-fcm lock Admin 13.8.0 / Functions 6.6.0 | Preserve exact active service versions at API boundary. If adding bridge calls to API Admin 13.10.0, test needed Auth APIs there; do not import StopIQ's dependency tree or revive retired FCM Functions. |
| Node API / web | StopIQ TypeScript 5.9.3; transitive Express 4.22.3, pg 8.23.1 | API Express 4.22.3, pg 8.23.0, argon2 0.41.1, jsonwebtoken 9.0.3; web TS 5.6.3, Vite 6.4.3, React 18.3.1, router 7.18.4 | Keep service locks unchanged initially; no need to align TS or React with Flutter. If a shared Node package is later introduced, compile it independently; propose pg 8.23.1 only as a separately tested API patch, not an audit edit. |
| Native Firebase / platforms | Android BoM 34.16.0, minSdk >=24; iOS target 15.0, Firebase pods 11.13.0 | Android BoM 34.11.0, compileSdk36, minSdk Flutter default; iOS Podfile target commented at13.0, no current pod lock verified | Do not copy Pods/Gradle wholesale. Reconcile redundant manual BoM/Analytics declarations with chosen FlutterFire family; common target must support Android24+ and iOS15+. Audit actual resolved native graph and privacy manifests. |

**Concrete version decision:** recommended initial Phase B is API integration with separate binaries and the exact service/app versions above retained; this is an explicit isolation proposal, not an untested “upgrade everything.” If a single embedded binary is mandatory immediately, one exact candidate using the already-tested StopIQ family is Core3.14.0, Messaging15.2.7, Auth5.6.0, AppCheck0.3.2+7, Firestore5.6.9, Functions5.5.2, RTDB11.3.7, Storage12.4.7, go_router17.5.0, google_fonts8.2.1, Riverpod2.6.1, Provider6.1.5+1, file_picker8.3.7, shared_preferences2.5.5 and intl0.20.2. **This deliberately downgrades ERP Core/Messaging and is high risk, not the recommended release choice.** It requires your approval and a resolver/native/device regression run; compatibility is not claimed merely from this list. Preferred eventual embedding should instead upgrade StopIQ to a coherent family supporting ERP Core4.6.0/Messaging16.1.3, but exact versions of all additional plugins require a separate authorized resolver exercise. The repositories do not supply that verified combined lockfile, and this audit does not invent one.

## 6. Staging target and production isolation

**Phase A target: none. Future local Phase B rehearsals: demo-stopiq only**, loopback Firebase emulators plus a synthetic local PostgreSQL fixture/API (no real Neon URL). A later cloud staging proposal is a **new dedicated `stopiq-integration-staging` Firebase project** or an owner-approved equivalent ending `-staging`; existence, availability and ownership are unverified. Do not reuse `vidya-nexus-dev` or `stop-iq` based on their names. Use a separate synthetic Neon branch/database, Render staging service/disk and Vercel preview, with no production credentials or data. A production-derived Neon branch may still contain child data; it is not automatically a synthetic fixture.

Confirmed for Phase A: no cloud/project was touched. **It is not honest to claim the current repositories make production access impossible in a future Phase B.** StopIQ has a real default project alias and a deploy script; ERP loads root `.env.local` outside production and provides migrations/seed/HTTP smoke scripts; defaults and URLs are not a sandbox. Neither a Git branch nor dry-run notification mode blocks all writes.

Before any Phase B execution, require a reviewed isolated harness: explicit project/endpoint allowlists; loopback-only local mode; no inherited ADC/service account, Neon URL, Resend key or production native config; network denied except loopback for local rehearsals; synthetic accounts/tokens only; deploy/migration/seed commands forbidden outside the fixture harness. For later separately authorized staging, a dedicated service account must lack production IAM, Neon credentials must reference only the synthetic DB, both push workers must be disabled/dry, and Resend must use a fake sender adapter. Validate every endpoint before processes start and refuse configuration drift. No guard was installed here because Phase A permits no code edits. Phase B must remain unstarted until you approve its scope and containment.

## 7. Ordered integration plan, risks and decisions

| Order | Proposed work / acceptance gate | Risk | Decision / owner |
|---|---|---|---|
| 1 | Approve revised architecture: Neon ERP authority, transport API + outbox, Firebase transport-only session exchange; leave old Data Connect kit unapplied | High | You / ERP architect: revise D1/D4, not D2/D3 |
| 2 | Decide standalone-first vs embedded-first, driver-only login, transport-admin grants, cross-branch siblings/multiple guardian policy | High | You / school and identity owners; no inferred privileges |
| 3 | Establish local synthetic fixtures and deny production connectivity; later choose/create isolated staging under separate approval | Critical | You / infrastructure owner: project IDs, budget, data boundary |
| 4 | Define wire contracts and UID mapping; map organization to tenant; implement read-only API adapter with keyset paging, minimal fields and snapshot/version consistency | High | ERP + StopIQ backend; same ErpGateway contract on fixture and API |
| 5 | Add narrowly scoped SQL link/membership/command/outbox tables and guarded assignment operation; scope/active-year/reference checks in transactions | High | ERP owner; additive migration review and rollback, no master-table replacement |
| 6 | Implement transport token exchange and revocation convergence; prove logout, role change, parent move, deactivated driver and wrong-tenant denial | Critical | Identity/security owners; explicit session checks and no privilege expansion |
| 7 | Add outbox relay, idempotent event receipt and reconciliation; test failure/replay/deletion and parent stale-data behavior | High | Backend/SRE; no raw ERP DB credentials in transport |
| 8 | Resolve app/package integration only for chosen binary strategy; single push dispatcher, routing, env names, foreground/background lifecycle | High embedded / Medium separate | Mobile owner; exact lockfile/native/device evidence before release |
| 9 | Rehearse migration/rollback, rules, load, notification dry runs and monitoring on isolated fixtures/staging | High | QA/SRE; existing M6 gates remain open until observed |
| 10 | Review audit/contract/security evidence, then seek a distinct pilot/cutover authorization | Critical | You / release authority; no production deployment in Phase B |

Decisions needed from you: approve Neon/API instead of reactivating Data Connect; select standalone-first or fund embedded dependency migration; define transport privilege and multi-scope identity policy; designate a genuinely isolated staging project and synthetic ERP environment; assign revocation/outbox/backup owners. No response is required to finish this audit, and no decision has been assumed as authorization for Phase B.

### Unverified facts and stop condition

Actual Render/Vercel deployments, Neon schema/data/migration state, configured FCM project/enabled flag, old deployed Firebase resources/rules/functions, real iOS/APNs setup, combined Flutter dependency resolution and future production isolation are unverified. No cloud inventory, build, test or dependency audit was run in Phase A. Older M1–M6 verification describes StopIQ's standalone/emulator implementation, not this newly discovered ERP integration. **Stop here; Phase B is not begun.**
