# Phase B1 report — pending Node 22 verification

Updated 4 December 2026 (Asia/Kolkata). **B1 is not complete:** the user requires a successful full Node 22 Functions build, lint and emulator run before completion. Node 24 interim execution was explicitly authorized after Node 22 was not found. Nothing was downloaded. No production/cloud project, Neon database, real credential, email or real push was used. No deployment or B2 work was performed.

Worktree: `/Users/pavankaranji/dev/StopIq`, branch `stopiq-integration`. VidyaNexusTheApp remains on its integration branch with a clean worktree. The Phase A audit was already untracked at B1 start and is preserved. No commit or push was made.

## Implemented

- [ERP_CONTRACT.md](ERP_CONTRACT.md) and [erp.openapi.json](erp.openapi.json): nine ERP endpoints plus two StopIQ receiver endpoints, schemas, dedicated scoped/rotatable service auth, user-session assertion issuance, IDs/guardian mapping, nullable photos, keyset pagination, transactional revisions, idempotency and errors.
- `HttpErpGateway` implements the existing typed read interface and M5 staff/assignment interface, with scoped response validation, timeouts, capped retries, stable command keys and pagination checks. Shared DTOs moved to `erp/types.ts`; HTTP requires updatedAt while old synthetic fixture compatibility remains. Runtime factories select HTTP when configured, retain the old emulator gateway for tests, and never select Data Connect in real runtime.
- Signed Ed25519 outbox receiver: key/purpose/scope/time verification, fresh nonce handling, semantic event dedupe, concurrency leases, sanitized dead letters and safe retry. Nightly reconciliation uses the same HTTP gateway. The legacy unsigned ERP Pub/Sub handler is no longer exported for deployment; historical direct-handler regression tests remain.
- Identity bridge: verifies signed ERP assertion, fetches/rechecks current identity authority, consumes the assertion once, enforces registered scope/local revocation/disabled-user checks, refreshes parent snapshots and mints a five-minute RSA-signed Firebase custom token. Token-bound namespaced claims and server-owned expiring grants prevent refresh from extending authority. Same-scope devices can retain their bounded grants; a scope/role/revision change invalidates old grants.
- Firestore/RTDB and user callables enforce bridge grant scope/role/expiry. Notification eligibility uses a separate ERP identity record so closed-app delivery is not disabled by app-grant expiry. Revocation updates that authority. Reserved `vn_` identities cannot bypass grant checks using legacy flat claims.
- Data Connect schema/connectors/templates/merge guide are archived under `integrations/vidyanexus/archive`; both installers are disabled. INTEGRATION.md, DECISIONS.md and CUTOVER.md now lead with the accepted API/Neon/isolated-project architecture.

## Verification — run on Node 24 (provisional)

| Check | Result |
|---|---|
| Functions TypeScript build | Pass — **run on Node 24** |
| Functions ESLint | Pass — **run on Node 24** |
| OpenAPI inventory/reference/retirement check | Pass — **run on Node 24**; structural check, not ERP endpoint certification |
| Complete emulator suite | **78 passed, 0 failed — run on Node 24** |
| Strict namespaced rules/readiness + bridge suite | **18 passed, 0 failed — run on Node 24**; overlaps main tests |
| Mobile Flutter analysis/tests | Clean, **16 passed — run on Node 24 verification host**; actual analyzer/test runtime is Flutter/Dart |
| Shared-package Flutter analysis/tests | Clean, **22 passed — run on Node 24 verification host**; actual analyzer/test runtime is Flutter/Dart |
| Node 22 build/lint/full emulator suite | **Not run — waiting for the user-provided local Node 22 binary** |

The final single-line removal of the legacy ERP Pub/Sub deployment export was followed by another build/lint/contract check, all **run on Node 24**. No production native/store build was attempted. Flutter package paths were regenerated with `pub get --offline`; no Flutter source or lockfile changed. Prior failed exploratory runs exposed schema strictness mismatches and test cache/teardown behavior; these were corrected before the passing results above. Rules tests use server-forced reads; cached client data is not evidence of current authorization.

Machine-readable provisional results: [evidence/b1-node24-verification.json](evidence/b1-node24-verification.json). Node 22 results must be recorded separately and compared; never relabel Node 24 results as Node 22.

## Tests added

`functions/test/erp-http.test.cjs` adds seven cases: shared gateway parity over 205 students/three pages; retry/timeout/auth/scope failure; revision/cursor conflict; idempotent assignment read/write; signature expiry/audience/key/scope/tampering; RS256 token verification/expiry; HTTP request/runtime rejection.

`functions/test/erp-bridge.test.cjs` adds nine cases: actual Auth-emulator custom-token sign-in and assertion replay; deactivated ERP user and cached-grant denial; role/expiry/foreign-data rules; disabled Firebase user/ERP outage; outbox replay/conflicts/dead-letter recovery; idempotent HTTP snapshot/nightly reconciliation; multi-device/tenant move; closed-app notification authority/revocation; simultaneous outbox processing and fresh retry.

Fixture server: `functions/test/fixtures/erp-server.cjs`. All identities, records, secrets and signing keys are synthetic; no ERP/Neon connection is possible through this fixture. The emulator explicitly does not validate production Firebase service-account signatures; the local RSA verification test checks construction, not production acceptance.

## Files changed

Paths are relative to StopIq; generated/cache files are excluded.

| Area | Files |
|---|---|
| New contract/report | `docs/ERP_CONTRACT.md`, `docs/erp.openapi.json`, `docs/B1_REPORT.md`, `docs/evidence/b1-node24-verification.json` |
| Updated decisions/status | `docs/INTEGRATION.md`, `docs/DECISIONS.md`, `docs/CUTOVER.md`, `docs/STOPIQ_STATUS.md` |
| New ERP implementation | `functions/src/erp/{types,http,signed,inbound,bridge,authority,endpoints}.ts` |
| Gateway/reconciliation wiring | `functions/src/erp/gateway.ts`, `functions/src/erp/sync.ts`, `functions/src/operations/{erp,common}.ts`, `functions/src/index.ts`, `functions/src/notifications/service.ts` |
| Rules | `firestore.rules`, `database.rules.json`, `storage.rules`, matching `integrations/vidyanexus/strict-rules/` files |
| Tests/tooling | `functions/test/erp-http.test.cjs`, `functions/test/erp-bridge.test.cjs`, `functions/test/fixtures/erp-server.cjs`, `functions/scripts/check-erp-contract.cjs`, `functions/scripts/check-dataconnect.cjs`, `functions/package.json` |
| Retirement | `integrations/vidyanexus/README.md`, disabled `install.mjs`; historical Data Connect schema/connector, query templates, M5 operations templates and MERGE_GUIDE moved into `archive/`, with archive README and disabled installer |

## Exact Phase B2 ERP-side work

The full field/path contract is in ERP_CONTRACT.md; these are required ERP changes, not changes performed by B1:

1. Implement scoped branch, student-page, guardian, class, assignment-read, assignment-write, eligible-staff and identity-state endpoints under `/api/integrations/stopiq/v1/tenants/{tenantId}/branches/{branchId}`. Add the ERP-session-authenticated `/api/integrations/stopiq/v1/identity/assertions` endpoint. Enforce the service credential capability and exact SQL scope; never expose generic query access.
2. Add a reviewed additive SQL migration after the actual current migration head: proposed `stopiq_student_transport`, `stopiq_transport_memberships`, `stopiq_service_credentials`, `stopiq_transport_commands`, `stopiq_branch_versions`, `stopiq_identity_versions`, `stopiq_outbox`. Require composite relationship checks, current-year validation, student/year assignment uniqueness, command hash/result retention, hashed service credentials and pending/lease indexes.
3. Append outbox/version changes atomically with every relevant master/link/capability/session change. Implement a leased SKIP LOCKED relay with immutable event IDs, fresh signed attempt envelopes, bounded backoff, explicit dead letters and operator replay. Preserve inactive old-scope identity tombstones and monotonic subject versions; do not deliver stale active authority after a move/revocation.
4. Keep ERP primary roles unchanged. Implement branch-scoped transport_admin/driver/parent capabilities, approved staff grants, derived guardian membership and a transport-only sign-in policy for drivers. Validate the live ERP session chain, organization/branch/user activity and capability before signing assertions. Keep all existing ERP guard behavior intact.
5. Implement separate-app assertion acquisition/renewal/logout and cross-scope behavior. Do not put service credentials or signing keys in apps. Run parity and abuse/replay/concurrency tests with the same schemas against synthetic fixtures before any separately authorized staging binding.

## Unverified and remaining limits

- **Node 22 verification is outstanding and blocks B1 completion.** Once the user provides its path, prepend it to PATH, confirm `node --version`, rerun Functions build/lint/full emulator tests and strict rules, and compare with this Node 24 baseline.
- No real ERP endpoint/schema/transaction/outbox/session behavior is implemented or verified here; VidyaNexusTheApp is untouched.
- B1 HTTP exports deliberately refuse cloud execution. Only an ephemeral emulator signer is bound. Real isolated-project IAM signing, key/secret rotation infrastructure, ingress controls/App Check policy and production Firebase acceptance remain later integration work.
- No deployment, hosted HTTP ingress test, real Neon access, real push, device test, signed native build or new staging project provisioning occurred.
- Client assertion renewal before the five-minute grant expires is not wired into the UI yet. Single active scope per UID is the boundary; simultaneous cross-branch sessions need policy. Offline grant expiry/background-device behavior is unverified.
- Bridged identities are denied direct Storage access. A scoped upload-capability path is needed before bridged admins can use document upload. Existing standalone identities retain their prior Storage behavior.
- Firestore, RTDB and Auth revocation is not one transaction. A partial outage requires retries and can leave an existing RTDB lease usable until its bounded expiry. Cached data and previously issued signed download links are not erased by revocation.
- Replay/receipt/dead-letter collections are server-only. Operational retention/TTL and alert ownership must be configured before a real staging release; B1 does not enable cloud TTL policies.

## Run locally

From `functions/`: `npm run build`, `npm run lint`, `npm run test:contracts`, `npm run test:b1`, `npm run test:emulators`, `npm run test:strict-rules`. Run Firebase suites sequentially; use Java 21 and existing cached emulator binaries. These commands explicitly target demo-stopiq. In both `mobile/` and `packages/stopiq_transport/`, run `flutter analyze` and `flutter test`; use offline dependency resolution if regenerating local paths. No install/download or Node-major substitution is automatic.

**Stop after B1 verification. Do not begin B2 or deploy.**
