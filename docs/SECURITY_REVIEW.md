# M6 security review — 2 December 2026

Scope: current StopIQ source, Firebase rules and callable entrypoints, migration/rehearsal tools, claims adapter, notification delivery, dependency manifests and release configuration. This is a local source review plus emulator tests, **not** deployed IAM/App Check certification. The Codex Security managed launcher timed out after 300 seconds before returning a scan ID; no managed scan or independent reviewer result is claimed. The requested manual review and executable negative tests continue independently of that unavailable service.

Threat model: unauthenticated clients, a parent from another tenant, an assigned/unassigned or revoked driver, and a compromised client with a valid token. Trusted boundaries: ERP identity/relationship service, privileged Functions service account, server-owned membership/RTDB grants and synthetic-only emulator tooling. Admin privilege is tenant/branch scoped in Firestore/callables; RTDB admin reads are tenant-wide by the accepted D3 policy. Infrastructure/IAM owners are outside client rules and require separate staging verification.

## Collection/path access matrix

All Firestore paths below are in **transport**. Default DB and unspecified paths deny clients. Server SDK bypasses rules and must use the guarded code/IAM. `A` means matching branch transport_admin, `D` assigned driver, `P` current guardian; namespaced claims take precedence, including malformed namespaces that fail closed.

| Path | Client read | Client write |
|---|---|---|
| tenants/T/branches/B | A | none |
| users/UID | A or scoped self | none |
| users/UID/devices and preferences | scoped self | none; validated callables |
| users/UID/inbox | scoped self | only own boolean read flag |
| buses, routes, students | A; assigned D; linked P | none; server/ERP |
| trips, attendance, events, legacy geofenceEvents | A; assigned D; linked P | none; lifecycle/boarding callables |
| trips/TRIP/etas | A, assigned D, linked P per ETA membership | none |
| drivers, reportFacts, reportDays, reportExports, audit | A | none |
| incidents and timeline | A | none; audited callable |
| notificationEvents and nested deliveries/attempts | A | none; outbox/worker only |
| config | A/D | A for non-operations config with matching tenant/branch; operations config callable only |
| driverInvites, parentInvites | A | A create pending scoped invite only |
| overrides | A or submitting P | P create for own child, allowed fields/date/pending only; approval callable |
| routeSubmissions | A or submitting D | scoped D create own pending submission; review callable |
| systemHealth, operationLocks, assignmentCommands, privacy requests/suppression, notificationDetection, migrations, ERP fixtures/sync scopes/leases/failures, token owners, access markers, dead letters, all unknown collections | none | none |
| tenants/T/config/release | none | none; trusted release operator only |
| RTDB liveTrips/T/TRIP/position and eta | active/unexpired grant: tenant A, branch assigned D, branch linked P; revoked markers deny D/P | position: assigned active D, exact scope, bounded coordinates/time/sequence, atomic immutable breadcrumb; ETA server only |
| RTDB liveTrips/T/TRIP/points | active/unexpired tenant A or assigned D; never P | assigned active D, immutable sequence/point and matching position |
| RTDB access, metrics, driverAccess, guardianAccess and all unspecified paths | none | none |
| Storage vehicleDocuments/T/B/vehicle/file | scoped A | scoped A, PDF/JPEG/PNG ≤10 MiB; delete allowed |
| Storage reports/privacy exports/all other paths | none by client SDK | none; private server writes, expiring signed capabilities |

Parent raw live location is unavailable after trip end/lease expiry. Historical route geometry is not historical live position; parent UI exposes own attendance/summary, while raw replay is admin-only. Signed export URLs are bearer capabilities until expiry; do not put them in logs/messages. Document MIME validation does not constitute malware scanning; only trusted admins upload, and scanning is an owner risk below.

## Callables and input validation

`scopeFor` accepts only authenticated transport_admin/driver/parent scopes from trusted claims. `activeScope` also checks cached-token revocation markers for parent/driver. Lifecycle methods check driver markers and assigned active trip inside guarded flows. M6 namespaces transport claims so ERP roles remain unchanged; host grants are server-only and use existing ERP guards.

- startTrip/endTrip/markAttendance/advanceStop: driver, assigned bus/trip, typed commands/status transitions/idempotency and operation/sync locks. New-trip kill switch preserves active trip recovery.
- route review/stop override resolution and all save/deactivate/assign/report/privacy/retention/incident/admin-list operations: branch admin; Zod validation, bounded ranges/files/cursors, immutable audit and conflict checks.
- registration/preferences/SOS: authenticated active scope, own device/profile; SOS recipient resolution is server-owned. Driver delay reports require assigned active trip. Broadcast requires admin confirmation, valid scope and existing rate limits; all-tenant broadcast requires the separate trusted tenantAdmin claim.
- parent history/contact: active parent, requested child belongs to current snapshot. Driver roster/detail: own assignment. System health: active branch admin only.
- setRoleAndSchool always denies; no client can self-provision roles. ERP event topics require publisher IAM and registered scopes. Pub/Sub envelopes allow only server event/delivery paths, not arbitrary document writes.
- emulator download endpoint is guarded by demo project/emulator mode and signed expiry. Real reports use private Storage V4 signed links.

Negative tests cover foreign parent trip reads, wrong-driver writes, first unsequenced telemetry, sequence aliases/regression, revoked drivers, malformed claim namespaces, active-only live reads, unauthorized health/report access and broadcast spam. Assigned devices can still fabricate plausible GPS: attestation and rules cannot prove physical location. Operations must treat unexplained jumps/stale data as a safety issue.

## App Check, keys and secrets

Flutter initializes Play Integrity on Android and App Attest on Apple outside emulator mode; the background tracking entrypoint activates it after recovery. Web uses an explicit reCAPTCHA site key. Callable Functions enforce App Check by default outside emulators; only an explicit staging observation override may disable enforcement. Enable Firestore/RTDB/Storage enforcement in the Firebase console **after** monitoring valid staging traffic and testing native recovery. Host VidyaNexus must activate App Check for its mounted module and retain its own guards. Emulator tests do not emulate genuine device attestation. Sources: [Flutter providers](https://firebase.google.com/docs/app-check/flutter/default-providers), [callable enforcement](https://firebase.google.com/docs/app-check/cloud-functions).

Use distinct Firebase projects/config for dev/staging/prod. Release tooling checks native project IDs; startup rejects mismatches. Restrict Maps Android keys by package+release SHA, iOS by bundle ID, web by exact HTTPS origin and enabled API. Firebase client config/API keys are identifiers rather than database authorization; apply relevant API restrictions without breaking Auth/App Check. Use ADC/Secret Manager for server credentials/APNs/service keys. Never commit keystores/passwords/service-account JSON or debug attestation tokens. Android release no longer falls back to debug signing. Do not log ID tokens, FCM tokens, signed URLs or raw ERP errors.

## Dependency audit and remaining risks

Evidence: `evidence/m6-npm-audit-before.json`, `m6-npm-audit.json`, `m6-npm-audit-production.json`, `m6-flutter-outdated.json`. Non-breaking npm fixes removed the initial critical advisory; no forced major downgrade/upgrade was applied. Remaining **19 dependency findings: 6 high, 13 moderate**; production-only tree has **6 moderate, 0 high/critical**. Counts include dependency chains, not 19 independently exploitable application bugs. Dev highs include pinned Firestore test SDK's grpc-js chain and tar in CLI tooling; production moderate chains include Pub/Sub/OpenTelemetry and glob/minimatch/rimraf. Follow exact advisory URLs/ranges in JSON. Flutter outdated reports newer versions, not vulnerability findings; it cannot certify SDK safety. Preserve coherent FlutterFire versions until native device regression is complete.

| Risk | Severity / owner | Required evidence/status |
|---|---|---|
| Host atomic membership/SQL checks, IAM and existing ERP claim writer are unbound | High / ERP lead | blocked: real host compile, parity, concurrent move and privilege preservation tests |
| Device attestation/enforcement and signed background GPS/push recovery untested | High / mobile + SRE | not run: physical staged matrix |
| Remaining dependency advisories and older FlutterFire/native SDK family | High for dev tooling; Moderate runtime / dependency owner | blocked pending patched compatible resolution or documented risk acceptance; never extract untrusted archives with affected CLI |
| Authentic-looking GPS from compromised assigned device | High / school safety + security lead | inherent trust limit; pilot anomaly review and physical observation required |
| Production signed export IAM/CORS/expiry and downloaded-file lifecycle | High / SRE + privacy officer | not run in staging |
| Notification audit/fan-out scale, scheduler unbounded pending scan, ERP whole-branch sync timeout | Medium / backend + SRE | local rehearsal evidence; real 20-school staging load not run; optimize/shard before scale gate |
| Admin document MIME spoofing/malware; incident free-text PII | Medium / security + school admin | add scanning/content policy; review restricted upload audience and free text |
| Shared identity writer races; claim grant byte limits/revocation procedures | Medium / ERP identity owner | serialize updates and test grant/revoke across ERP modules |
| Managed independent security scan unavailable | Medium / security lead | not run: launcher timeout; arrange independent review |
| Backups, retention, consent/request handling, logging access | High / privacy officer | blocked pending institutional policy/restore/request rehearsal |

No production-safe or exhaustive-security claim is made. GO_NO_GO.md keeps these gates open.

Namespaced revocation leaves an empty `transport:{}` tombstone so an existing ERP role named driver/parent cannot regain access through legacy fallback. All top-level host fields remain unchanged. Flat legacy StopIQ-only identities still have their transport-owned root fields removed.

Shared ERP deployments must use the generated strict-claim rule variants and `STOPIQ_REQUIRE_NAMESPACED_CLAIMS=true` from MERGE_GUIDE.md. Otherwise a pre-existing ERP role named driver/parent could be interpreted as a legacy StopIQ role. The standalone compatibility path is deliberate migration support, not the host's final policy. Strict variants are separately emulator-tested; deployed host enforcement is still an owner gate.
