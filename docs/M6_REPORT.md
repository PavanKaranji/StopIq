# M6 delivery report — 3 December 2026 (Asia/Kolkata)

Scope: M6 only, following acceptance of M1–M5. All execution was local, using demo emulators and synthetic records. No production deployment/data changes, real pushes, store upload or staging deployment occurred. **Implementation/preparation is complete; production and a real pilot remain NO-GO** pending [GO_NO_GO.md](GO_NO_GO.md). The workspace has no Git metadata; the inventory below identifies work files rather than claiming a Git diff.

## Delivered

- **Cutover kit:** additive StudentTransport schema/connector package, idempotent local installer, relationship preflight, trusted host-guard claims extension and exact merge paths/commands. Transport authority uses a nested namespace; grant/revoke preserves unrelated ERP roles, including host roles named driver/parent. Shared-host rollout requires the strict rule variants and `STOPIQ_REQUIRE_NAMESPACED_CLAIMS=true`; legacy flat claims remain only for the standalone compatibility path. The actual ERP schema, guard insertion point and atomic relationship checks must be bound in VidyaNexus.
- **Contracts and migration:** a reusable gateway contract checks normalized shapes, scope, guardian relationships, current-year/class membership and pagination. It runs against the emulator gateway and a Data Connect executor adapter; live connector parity is not claimed. Historical completed trips use reviewed identity mappings, provenance, create-only writes, idempotent journals and push suppression. Rollback preserves a whole trip when its records changed or attendance was added; clean rollback is atomic per trip. Unknown geometry/timestamps are not invented. [CUTOVER.md](CUTOVER.md) covers review output, order, verification, before/after-new-write rollback and independent backup ownership.
- **Load/failure rehearsal:** scripts for 20 buses/600 students, synthetic staging replay and editable cost assumptions. Actual local handlers exercised GPS, ETA, detection, fan-out and dry-run delivery. Injected outage/backlog/token-rotation/ERP failure and duplicate-start tests pass. A ten-minute 120-point offline FIFO test passes. Notification audit contention discovered by the load run was fixed using consistent snapshots and optimistic version preconditions, with terminal retries repairing totals without resending.
- **Operational hardening:** bounded branch-admin system-health screen, sync watermark/backlog/failed-send/stale-trip metrics; tenant/trip correlation logs; sanitized ERP errors; mandatory sequenced atomic telemetry; App Check activation in foreground and recovered tracking entrypoints; enforced callable App Check outside emulators; per-tenant expiring live-send leases and a new-trip kill switch. Emulator/default sending stays dry. Monitoring/alert definitions and budget procedures are documented, not installed.
- **Release preparation:** version 0.6.0+6, changelog, explicit dev/staging/prod compile configurations and project-mismatch checks; Android signing no longer falls back to debug keys. These are Dart compile configurations, not additional native bundle IDs/product flavors. Signing/TestFlight/Play steps, privacy/store drafts, physical-device gates and a staged one-school pilot/previous-process rollback are documented.

## Verification evidence

| Check | Result / limits |
|---|---|
| Functions lint, TypeScript build, connector static checks | Pass; actual host Data Connect compile remains blocked |
| Main emulator suite | 62 tests passed; includes M1–M5 regression and M6 readiness/failure drills |
| Strict host rules/readiness suite | 9 passed, overlapping main tests; rerun after final conflict-safe history rollback change |
| Flutter mobile / shared package analysis | Both clean |
| Flutter tests | 16 mobile + 22 shared-package tests passed |
| Authenticated M5 operations smoke | Pass: callable CRUD, scope, history/roster, CSV/PDF output and expiry, contact masking, cached-token revocation |
| Actual emulator trigger/PubSub notification smoke | Pass: exact six full-trip events and six grouped dry-run log/inbox entries; replay/end adds no duplicates |
| Web / Android / iOS compilation | Web release, Android debug APK and unsigned iOS simulator pass; isolated native checkout used, App Check pod lock copied back |
| Merge kit installer | Local temporary host directory: dry-run, apply and idempotent repeat pass; no real ERP repo touched |
| History rollback | Dry-run/apply/repeat/clean rollback, changed attendance and added attendance preservation pass; no historical pushes |
| Managed independent security scan | Not run: launcher timed out before returning a scan ID; manual review/tests are separately documented |

The nine strict checks are not nine new unique tests on top of 62. The final history guard is covered by that rerun; the main suite preceded that isolated script/test refinement. Local Node is 24 while Functions targets Node 22; deployed-runtime parity is part of staging validation. Native compilation does not prove signing, real Maps rendering, device attestation, background survival or notification display.

New test files: `functions/test/readiness.test.cjs`, `functions/test/failure-drills.test.cjs`, `mobile/test/release_environment_test.dart`. Extended tests: shared `operations_test.dart` (nested claims/health and large text), `tracking_test.dart` (ten-minute FIFO); Functions `transport.test.cjs` (mandatory atomic telemetry and sanitized sync failure); mobile `widget_test.dart` for release bootstrap compatibility.

### Load and cost evidence

[LOAD_REHEARSAL.md](LOAD_REHEARSAL.md) and [m6-load.json](evidence/m6-load.json) record 240 atomic GPS updates/480 child writes over 55.15 seconds (target 4 atomic writes/s), 60 events, 1,800 dry-run deliveries, peak outbox 1,800 → 0, no transient retries and **zero real pushes**. Local p95: ETA 126.10 ms, detection 89.35 ms, fan-out 431.39 ms, dry-run send 79.86 ms. Actual cloud function latency/invocations and Pub/Sub backlog are explicitly unmeasured. The initial failed contention observation is retained as evidence.

The editable monthly planning model estimates USD 74.14 / 370.68 / 1,482.73 for 1 / 5 / 20 schools, or 96.38 / 481.89 / 1,927.55 with 30% contingency. This is not a billing quote: review region rates, measured read amplification and excluded ERP SQL/Maps/SMS/Storage/logging/backups/taxes. Audit recipient reads, scheduler pending scans and whole-branch ERP sync remain scale hot spots.

## Files created or changed

Paths below are relative to this repository. Generated build/cache/log files are excluded.

| Area | Files |
|---|---|
| Rules/config | `database.rules.json`, `firestore.rules`, `firestore.indexes.json`, `storage.rules`, `firebase.strict-emulators.json` |
| Backend claims/readiness | `functions/src/claims.ts`, `readiness/controls.ts`, `readiness/health.ts`, `index.ts`, `transport.ts`, `telemetry.ts` (the latter paths are under `functions/src/`) |
| Backend integrations | `functions/src/erp/contract.ts`, `erp/sync.ts`, `notifications/service.ts`, `notifications/triggers.ts`, `operations/admin.ts`, `operations/erp.ts`, `operations/lifecycle.ts`, `operations/triggers.ts` |
| Backend tooling | `functions/scripts/check-dataconnect.cjs`, `cost-model.cjs`, `erp-contract.cjs`, `history-migration.cjs`, `load-rehearsal.cjs`, `staging-replay.cjs`, `operations-smoke.cjs`; `functions/package.json`, `package-lock.json` |
| Backend tests | `functions/test/readiness.test.cjs`, `failure-drills.test.cjs`, `transport.test.cjs` |
| ERP kit | `integrations/vidyanexus/{README.md,MERGE_GUIDE.md,install.mjs,relationship-checks.mjs,contract.example.json}`, `claims/transport-claims.ts`, connector `queries.gql`/`mutations.gql`, `strict-rules/{firestore.rules,database.rules.json,storage.rules}`; existing additive schema/read templates remain part of the kit |
| Flutter shared package | `packages/stopiq_transport/lib/src/core/firebase/firebase_providers.dart`, `integration/tenant_context.dart`, `operations/screens.dart`, `operations/strings.dart`, `tracking/trip_tracking.dart`; package `pubspec.yaml`, `pubspec.lock`, `test/operations_test.dart`, `test/tracking_test.dart` |
| Standalone app | `mobile/lib/main.dart`, `lib/release_environment.dart`, `config/{dev,staging,prod}.example.json`, `test/release_environment_test.dart`, `test/widget_test.dart`, `pubspec.yaml`, `pubspec.lock`, `.gitignore`, `android/app/build.gradle.kts`, `ios/Podfile.lock`; Flutter regenerated native plugin registrations for App Check |
| Release tooling | `tools/release/build.py`, `tools/release/strict_claim_rules.py`, `CHANGELOG.md` |
| New documentation/evidence | `docs/{M6_REPORT,CUTOVER,LOAD_REHEARSAL,MONITORING,SECURITY_REVIEW,RELEASE_PREPARATION,STORE_MATERIAL,PILOT,GO_NO_GO}.md`; `docs/evidence/m6-*.json` |
| Updated documentation | `docs/{STOPIQ_STATUS,DECISIONS,INTEGRATION,RELEASE_CHECKLIST,RUNBOOK}.md` |

## Owner actions, in order

1. Assign named ERP, release, mobile QA, SRE, security, finance and school/privacy owners in [GO_NO_GO.md](GO_NO_GO.md). Resolve/accept dependency advisories and arrange the independent security review. npm retains 19 findings (6 high/13 moderate); production-only tree has 6 moderate, no high/critical. These are dependency chains, not proof of application exploitability.
2. In VidyaNexus, follow [MERGE_GUIDE.md](../integrations/vidyanexus/MERGE_GUIDE.md): map actual ERP relationships, insert trusted namespaced claims into existing guards, use strict transport rules, compile the connector and run the same contract against real staging data. Serialize shared claims writers and prove existing ERP permissions survive grant/revoke.
3. Provision a dedicated synthetic staging environment through your approved process. Configure distinct Firebase projects, restricted Maps keys, APNs/FCM identities, App Check, private Storage signing/IAM/CORS, indexes/schedulers, monitoring/alerts and budgets. Keep notification sending dry until a separately approved device test.
4. Run the staging replay and real failure/restore drills; record Cloud Monitoring latency/backlog/billing. Sign off reviewed legacy mappings and independent cross-store backup/rollback. Never remove the emulator guard to reuse rehearsal migration scripts against production.
5. Prepare signed AAB/IPA and run physical Android/iOS GPS, offline/recovery, attestation, APNs/FCM, sibling/multi-device, locale and deep-link tests. Complete TalkBack/VoiceOver, Kannada PDF/text and real document-picking review.
6. Approve institution-specific retention, source suppression, privacy/store declarations and previous-process fallback. Close pilot entry gates, then separately authorize the one-school pilot described in [PILOT.md](PILOT.md). Production deployment requires another explicit authorization.

## Repeat local checks

Use installed Flutter, Node dependencies and Java 21. From `functions/`: `npm run lint`, `npm run build`, `npm run test:contracts`, `npm run test:emulators`, `npm run test:strict-rules`, `npm run test:operations`, `npm run test:notifications`, `npm run test:load`. Run emulator commands sequentially because they share ports. In both `mobile/` and `packages/stopiq_transport/`, run `flutter analyze` and `flutter test`. Cost model: `npm --prefix functions run cost:model`. Emulator-only migration commands and environment variables are in CUTOVER.md/OPERATIONS.md.

## Honest unverified claims

No real ERP schema/SQL/connector deployment or host authorization parity; no production history inventory or backup restore; no cloud scale, cold-start, Pub/Sub-backlog or bill measurement; no actual FCM/APNs delivery; no physical GPS/battery/OS-kill evidence; no genuine App Check attestation/enforcement; no signed store build/review; no complete screen-reader or human Kannada review; no institution/legal privacy approval; no independent security scan result. Monitoring and alert policies are setup definitions, not active cloud resources. These limitations are explicit release gates rather than passed checks.
