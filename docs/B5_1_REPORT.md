# B5.1 identity boundary review — 2026-12-10

Both repositories remain on `stopiq-integration`. Only a failed email-discovery privacy check required runtime changes. Existing ERP auth routes/roles, schema, Flutter behavior and Firebase security rules are unchanged. No cloud, Neon, downloads or real credentials were used.

## 1. Scope ownership — passed

ERP `choices()` queries memberships using the authenticated session's user ID, validates the live scoped session and capability, and computes handles for that subject. Assertion issuance finds the requested handle only in that fresh list. StopIQ phone selection repeats verified-phone discovery and matches the handle only in that phone owner's returned choices before requesting the ERP assertion.

Proof: `scripts/stopiq/b5-discovery.test.cjs`, test **B5 discovery uses live memberships, hides IDs, rejects forged handles and client IDs**, rejects `keyFor(ownScope, anotherUser)` with 403 and accepts a valid second scope. The real PostgreSQL B5 drill additionally rejects an ungranted other-organization scope. StopIQ `functions/test/erp-access.test.cjs`, test **B5 phone discovery derives registration; rejects client scope IDs and forged choices**, rejects a foreign handle with 403 `scope_not_available`.

## 2. Discovery privacy — failure found and fixed

Before B5.1, the transport email adapter reused AuthService's early unknown/inactive-user return, so unknown users skipped Argon2. Locked accounts and inactive tenants could also return a distinct policy error before password verification. These were observable account-existence signals.

The transport-only preflight now checks rate limits, verifies a real password hash or an equivalent-cost dummy Argon2id hash, and returns the same 401 `invalid_credentials` JSON for unknown accounts and wrong passwords on known/locked/inactive accounts. Only password-proven users reach the unchanged ERP policy guards. AuthService re-reads/re-verifies on success to preserve its checks if the record changes during preflight. All transport-login responses use a common 200 ms minimum response time. A new SQL-backed 30/IP/minute login limit applies before lookup, alongside the existing 6,000/IP/minute outer ceiling and ERP default 5 failed attempts/email and 20/IP per 15 minutes.

Proof: three new tests in ERP `scripts/stopiq/b51-review.test.cjs` cover real Argon2 work, uniform error status/body, six account conditions, response floor, pre-lookup rate rejection, retained policy checks and default-off routing. Final integrated local observations: unknown 229 ms, known 207 ms, inactive 205 ms, locked 205 ms, inactive tenant 205 ms, unset password 206 ms. This is a common password-work/timing class; it is not a claim of mathematically constant latency under arbitrary load or on a deployed network.

Phone school resolution is performed only after Firebase token verification with revocation checks, phone-provider verification and comparison with the current, non-disabled Auth user's phone. No app-supplied phone can trigger lookup. New StopIQ **B5.1 phone lookup never runs before verified phone ownership** test asserts zero ERP lookups for invalid tokens, password-provider tokens, missing phone, disabled users and changed phone numbers. The emulator phone-discovery test additionally sets the UID rate counter to 30 and verifies 429 before ERP lookup.

The privacy boundary is unauthenticated discovery. A person who proves credentials necessarily receives their own scopes or no-access/revoked errors. ERP phone-option is a separately authenticated, scoped, audited service API, not a public number-existence API. Existing `/auth/login` and Firebase's own SMS provider endpoints were not redesigned or remotely tested in B5.1; do not interpret this as an enumeration audit of every ERP/provider endpoint.

## 3. Client scope/role fields — passed for the B5 sign-in boundary

ERP login/options/assertions reject extra tenant, branch, role and subject fields. StopIQ signed-assertion exchange derives scope only from the verified signed payload and rejects client IDs/role; phone discovery/selection rejects tenant, branch, role and phone fields and accepts only an optional opaque scope handle.

Proof: expanded ERP B5 discovery test checks all four fields on all three endpoints. StopIQ **B5 assertion exchange derives signed scope and rejects client IDs before runtime** checks tenant/branch/role. The expanded emulator phone test checks each forbidden field independently (422), plus foreign scope selection (403).

Explicit compatibility boundary: service resource APIs and branch-admin grant APIs still accept scoped resource IDs/desired roles, then independently authorize the service credential or live branch-admin authority. The pre-B3 scoped assertion compatibility route also remains behind explicit STOPIQ_ENABLED=ON and STOPIQ_ACCESS_ENABLED=OFF; it accepts scope IDs but checks live session membership and DB grants (existing API test **identity assertions use live capabilities/session; deactivated, role-changed and other-tenant users fail**). These selectors are not access grants. A literal claim that no API anywhere accepts an ID or role would be false; B5 public sign-in never uses such fields to derive authority.

## 4. Default-off flags — passed

`mountStopiq` mounts nothing unless STOPIQ_ENABLED is exactly `true`; discovery and access routes additionally require STOPIQ_ACCESS_ENABLED exactly `true`. SQL capture/access controls default false and the access transaction checks the database gate. New B5.1 default-off test requests login/options/driver discovery with unset main flag, false main flag and false access flag and gets 404 without touching the store. Existing ERP tests run unchanged with both flag states. The StopIQ Functions **B3 endpoints default OFF** emulator test remains in the gate.

## Verification

All Node commands use installed Node v22.23.5. Full gate: `./scripts/check-all`; logs `/tmp/stopiq-b5-checks-CStv0W` and `/tmp/stopiq-b51-check-all.log`. Gate passed with zero failures:

| Check | Result |
| --- | --- |
| Unchanged ERP suite, flags OFF / ON | 167 / 167 passed, plus existing structural/web checks |
| ERP integration and cross-repository HTTP gateway contract | 34 passed, 0 skipped |
| Local PostgreSQL B3/B5 and B2 rehearsals | 10 + 12 passed, 0 skipped |
| Firebase emulator suite | 91 passed, 0 skipped |
| Functions TypeScript build / ESLint / OpenAPI structure | passed |
| Flutter shared / mobile / demo-mode shared tests | 49 / 17 / 49 passed |
| Flutter analysis | passed with `--no-fatal-infos`; existing 48 shared + 2 mobile deprecation infos remain |
| Both repositories `git diff --check` | passed |

The first integrated-gate attempt correctly refused occupied emulator ports; the owned demo was then stopped and the complete gate rerun successfully. Summary evidence: [check-all.txt](evidence/b51/check-all.txt). No tests were skipped, and no existing ERP tests were modified.

## Changed files

- VidyaNexus: `server/neon-api/src/stopiq/discovery.js`, new `transport_login.js`; expanded `scripts/stopiq/b5-discovery.test.cjs`, new `b51-review.test.cjs`.
- StopIq: expanded `functions/test/b5-identity.test.cjs` and `erp-access.test.cjs`; privacy clarification in `docs/ERP_CONTRACT.md` and `docs/erp.openapi.json`; this report.

The owned local demo was stopped to free ports for isolated tests; synthetic files were retained. Restart with `./scripts/start-demo` when needed. No native/device or production-network verification was performed for this backend-only review.
