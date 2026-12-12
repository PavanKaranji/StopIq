# B5 — identity investigation and implementation report

## Investigation — 9 December 2026 (before contract/code changes)

Both repositories are on `stopiq-integration`. This investigation read repository files only: no Neon, cloud project, deployment, credentials or downloads. Repository schema guarantees are described below; no claim is made about an uninspected production database's migration state.

### Can email identify the user without an organization?

**Yes, in the checked-in ERP schema and authentication implementation.** `server/neon-api/migrations/003_server_auth.sql` creates the global unique index `users_email_lower_uidx ON users(lower(email))`; migration 001 also has an email unique index. No later migration removes those indexes. `server/neon-api/src/auth_store.js:findUserByEmail` matches `lower(u.email) = lower($1)` without an organization argument, joins organization/branch activity, and returns the user. `auth_service.js:normalizeEmail` trims and lowercases email. B5 does not require an organization identifier to disambiguate email, or a change to existing email uniqueness.

### Existing login request and response

`server/neon-api/src/auth_routes.js` exposes POST `/auth/login` with `{email,password}`. `X-Vidya-Client` is `web` (default) or `mobile`. `AuthService.login` checks rate limits, known/active user, active organization/branch, lockout and password, then the existing channel role guard. Web blocks parent/teacher; mobile allows parent/teacher/principal only. These guards must remain unchanged. A new StopIQ-specific adapter must choose a permitted existing channel from authenticated ERP authority rather than asking the user to choose a role or broadening those guards.

Success contains `{accessToken,refreshToken,expiresIn,user}`. Public user fields are `id,email,name,role,organizationId,branchId,requiresPasswordSetup,passwordResetRequired`. JWTs contain subject/session IDs, issuer/audience and times; transport authority is separately loaded from the DB. Login does not currently return school/branch display names, transport capabilities, or all eligible transport scopes.

### Why the StopIQ form asks for tenant, branch and role

`packages/stopiq_transport/lib/src/integration/erp_login_screen.dart` collects IDs and a parent/admin/driver mode and calls `ErpSession.configure`. The B3 contract requires `{tenantId,branchId}` for ERP assertion issuance and the StopIQ phone exchange. The mode selects email versus phone and chooses `X-Vidya-Client: mobile` for parents or `web` for admins. It does not grant the role: ERP membership and signed assertion checks remain authoritative. Demo branch controls merely prefill IDs. These are integration details exposed to users because no authenticated scope-discovery operation exists yet.

### Fresh-login revoked message and duplication

`erp_session.dart:SessionHttp.post` discards the response error code and labels **every 401 and 403** as expired/revoked access. Wrong credentials, channel denial and absent transport capability therefore receive the same misleading message. `ErpLoginScreen` renders the error locally while `src/app.dart:StopIQApp` renders `ErpSessionState.message` in a global banner, causing duplication and shifting the form. B4.3's initial native attempt contained an adb password-entry artifact; correct credentials subsequently succeeded. That error was not evidence that a fresh session was revoked.

### Scope discovery design constraints for B5

- Derive email identity from verified credentials/live ERP session, then enumerate current grants and active guardian relationships, returning names and transport roles.
- Derive phone solely from a verified Firebase phone session. Discover only matching active registrations inside the service credential's configured scope allowlist, even when registrations span schools.
- The chooser selects a server-issued, identity-bound scope handle; clients cannot submit arbitrary tenant/branch/role values. Revalidate current authority when exchanging or switching. Remembering a choice is a UI preference, never authorization.
- Preserve existing ERP roles, login guards, default-off flags, signing purposes, assertion replay prevention and Firebase rules. Add narrowly scoped endpoints rather than exposing an unscoped directory or weakening service credentials.
- Current Firebase authority holds one active tenant/branch/role per bridged UID. Cross-device scope switching, renewal and revocation must be tested; never silently treat an arbitrary client-selected role as authority.

## B4.5 prerequisite

Completed before B5 build work in separate StopIQ commit `d1389b6` (`B4.5: reuse Firebase apps and complete local sign-out despite cleanup failures`). The read-only identity investigation above preceded it. B4.5's native sequence and limitations are recorded in `docs/evidence/b4/B4.5.md`.

## B5 implementation

- Credential-only StopIQ branding and Email / Phone tabs; no tenant, branch, role or demo-branch inputs. Demo-only expandable synthetic-account prefill panel. Keyboard-safe scrolling, descriptive field labels, single error region and named multi-scope chooser. One scope proceeds automatically; multiple scopes require selection and mark the last saved choice.
- Additive ERP `/identity/login` and `/identity/options`, with the existing default-off access gates. Login derives the existing ERP web/mobile channel, then uses unchanged AuthService password checks, lockouts and session issuance. Current DB memberships/session chains supply names, role and scope. No ERP primary-role/guard/schema changes.
- The access-enabled assertion endpoint selects only a server-derived, subject-bound `scopeKey`. StopIQ accepts only the signed assertion and derives scope after signature/purpose/audience/expiry verification. Phone discovery verifies Firebase phone proof and current user, searches only service-credential allowlisted scopes, and revalidates the selected registration. Client scope/role/subject fields are rejected; handles are not authority.
- The service-only `/identity/driver-option` endpoint returns current names and registered driver authority. Missing registration and a revoked registration remain distinct; service credential/ERP failures abort discovery rather than quietly returning incomplete choices.
- Existing counter locking is used to advance an older valid scope's issuance revision when switching; Firebase authority never rewinds. This does not mutate capability grants. Real capability/session changes retain their transactional outbox and immediate revocation behavior.
- Profile switchers for parents, drivers and admins display ERP names. Removed the old hardcoded parent account and fake driver name/bus cards. A saved active/buffered driver trip prevents choosing another scope; offline capture/upload-gating behavior remains unchanged.
- Wrong password, absent access, actual expired/revoked access and connectivity errors have distinct wording. The fresh form no longer interprets every 401/403 as revocation or duplicates its message in a global banner. The driver screen and retained notifier tolerate identity removal without constructing an unauthorized repository; unauthenticated trip commands still fail.
- Identical root AGENTS.md files, `docs/WORKSPACE.md`, and `scripts/check-all` establish sibling repository checks and the contract source of truth. Contract and OpenAPI describe the B5 amendment. Demo scripts use discovery, and a fourth scoped registration for Driver 2 supplies the two-branch chooser example through the real ERP registration endpoint.

## Automated checks

All Node commands below ran on **Node 22.23.5**; Flutter is **3.50.2** with installed/cached packages only.

| Check | Observed result |
|---|---|
| `./scripts/check-all` | PASS; zero failures; full logs `/tmp/stopiq-b5-checks-HRU1Tw` |
| Existing ERP tests, flags OFF | 167 passed; existing tests unchanged |
| Existing ERP tests, flags ON | 167 passed; existing tests unchanged |
| ERP integration + actual StopIQ HTTP gateway contract | 31 passed, zero skipped |
| Disposable local PostgreSQL rehearsal | 10 B3/B5 tests + 12 B2 tests passed; migrations and rollback exercised only on the temporary local cluster |
| Firebase emulator Functions/rules suite | 90 passed, zero skipped; `demo-stopiq` only |
| Shared Flutter tests | 49 passed after the final provider/profile fixes; demo-mode run also passed |
| Mobile Flutter tests | 17 passed after the final provider fix |
| Functions build / lint / OpenAPI structural check | PASS |
| Shared/mobile analysis | Zero errors/warnings with `--no-fatal-infos`; shared retains 48 Flutter material/onReorder deprecation infos (including the new test's material import). Plain fatal-info analysis is not claimed clean. |
| Demo safety tests | 5 passed |
| All documented synthetic accounts via actual ERP/Firebase APIs | 16 passed (2 ERP-only principals, 9 parents, 2 transport admins, 3 drivers) |
| Final offline Android debug APK | Built successfully; existing Kotlin-plugin future-compatibility warnings remain |

B5.2 analyzer correction: the initial report missed two shared analyzer warnings at `session_end.dart:19` (`dead_code` and `dead_null_aware_expression`) alongside the 48 shared infos. `code ?? ''` could not fall back because both exception types supplying `code` have non-nullable string fields. The fallback was removed; this was harmless dead code and did not mask a null-code failure path. The separate nullable-message fallback remains in use, and a test covers an `unknown` platform code with no message. Current `check-all` analysis has zero errors/warnings and enforces ceilings of 48 shared infos and 2 mobile infos. The remaining deprecation cleanup is assigned to the planned toolchain upgrade; see [B5.2 evidence](evidence/b5/B5_2.md).

The full cross-repo gate passed before the final Flutter-only native fixes. Those fixes were followed by the complete shared/mobile Flutter suites, analysis and a final offline APK build; backend code changes afterward were formatting only. Initial combined-run failures were a missing synthetic `NODE_ENV=test` and a new test inheriting a deliberately disabled phone fixture. Both were corrected and the complete gate rerun successfully.

New regression coverage includes credential-only tabs and phone inputs, fresh form/no false revocation, each single error message, one-scope continuation, multi-scope selection/remembered preference, no exposed identity fields, 320×500 layout at 1.6× text scale with keyboard insets, driver auth teardown, signed-scope derivation, forged client IDs/handles, phone-proof scope discovery, missing/revoked grant versus service outage, default-off DB gate, live ERP deactivation/revocation, and monotonic selection revisions. The real PostgreSQL API is exercised by the actual StopIQ HTTP gateway for branch and phone-registration metadata.

## Native verification

Run on `emulator-5554`, Android 16, through `./scripts/run-demo-android emulator-5554` and automatic adb reverse. Evidence is in `docs/evidence/b5/`.

| Scenario | Observed screen |
|---|---|
| Fresh sign-in | StopIQ logo, Email/Phone tabs, credential fields and collapsed Demo accounts; no role/tenant/branch fields or false revoked banner |
| Wrong parent password | One “The email or password is incorrect.” message |
| `parent1@demo.stopiq.test` | Parent home with assigned synthetic child; Profile shows Demo Parent 1 / StopIQ Synthetic School / North Demo Campus / parent |
| `transport1@demo.stopiq.test` | Real transport-operations home; Profile shows ERP-derived admin identity and North |
| `+15555550101 / 123456` | Driver home, DEMO-1 and Demo Route 1 |
| `+15555550102 / 123456` | Named North/South chooser; North opens DEMO-2; Profile reopens chooser with North marked last selected; switching to South shows the cover-driver name and South branch |
| South cover-driver | Correctly shows no bus/route assigned; no trip was started |

Parent reconciliation took about 14 seconds in the captured local login. A one-scope selection/loading state can be visible briefly while exchange completes; no user scope selection is required. The pre-cleanup driver-profile screenshot is explicitly named `08-driver-profile-before-stub-removal.png`; the obsolete fake identity card was subsequently removed. Hot-reload-era logs retain the earlier driver teardown error as evidence; final cold-launch verification passed: Driver 1 signed in and logged out, and process 14763 logged zero unhandled exceptions, duplicate-app errors or missing-default-app errors. See the evidence README for the distinction between intermediate hot-reload logs and the final APK.

## What is not verified / limitations

- No cloud project, Neon/remote database, deployment, real credential, real SMS or real push was used. Production identity runtime remains intentionally unbound; this is not a staging/production security certification.
- iOS, physical-device background GPS, real phone auth/APNs/FCM, web-native login UI, TalkBack and a physical keyboard/font-scale accessibility review were not run. Small-screen/large-text/keyboard behavior is covered by widget tests and ordinary emulator keyboard use.
- The native multi-scope case spans two branches of one synthetic school. Cross-organization attacks are tested on the server, but a real multi-school phone account and a native multi-branch email account were not exercised.
- Only one transport role per subject/branch exists in the current ERP membership model. Multiple scopes can carry different roles; this change does not add simultaneous roles within one branch. Email users remain in their ERP organization; phone discovery can span the configured service allowlist.
- No passwords or ERP refresh tokens are persisted. After a process restart, email renewal/switching may require signing in again; Profile metadata is populated during discovery rather than persisted. Driver phone proof can renew the stored opaque scope preference. Revoked/stale writes continue to be denied server-side.
- Firestore permission-denied listener warnings can occur during logout/scope replacement as old listeners lose access. These are not grounds to loosen rules. Android logs also contain emulator/App Check placeholder and Google Play service warnings. Existing admin header title truncation and unrelated operational-screen polish were not expanded into this sign-in task.
- No migration is needed for B5. Enable only the documented local demo flags. Real isolated-project auth/signing/App Check binding remains a separate reviewed task; do not point this rehearsal at production.

## Run locally

```sh
cd ~/dev/StopIq
./scripts/stop-demo
./scripts/check-all
./scripts/start-demo
./scripts/run-demo-android emulator-5554
```

Use the expandable Demo accounts panel or the credentials in `docs/DEMO.md`. Run the all-account API check with `/opt/homebrew/opt/node@22/bin/node scripts/demo/check-logins.cjs`. Stop the owned demo before `check-all` because its regression suite owns the emulator ports. No tools or dependencies are downloaded.

## Files changed per repository

### StopIq

- `AGENTS.md`
- `docs/B5_REPORT.md`
- `docs/DEMO.md`
- `docs/ERP_CONTRACT.md`
- `docs/WORKSPACE.md`
- `docs/erp.openapi.json`
- `functions/scripts/check-erp-contract.cjs`
- `functions/src/erp/access.ts`
- `functions/src/erp/endpoints.ts`
- `functions/src/erp/http.ts`
- `functions/test/b5-identity.test.cjs`
- `functions/test/erp-access.test.cjs`
- `functions/test/erp-http.test.cjs`
- `mobile/test/trip_lifecycle_test.dart`
- `packages/stopiq_transport/lib/src/app.dart`
- `packages/stopiq_transport/lib/src/features/driver/presentation/driver_providers.dart`
- `packages/stopiq_transport/lib/src/features/driver/presentation/screens/driver_home_screen.dart`
- `packages/stopiq_transport/lib/src/features/parent/presentation/screens/parent_home_screen.dart`
- `packages/stopiq_transport/lib/src/integration/erp_login_screen.dart`
- `packages/stopiq_transport/lib/src/integration/erp_session.dart`
- `packages/stopiq_transport/lib/src/operations/screens.dart`
- `packages/stopiq_transport/test/b5_login_test.dart`
- `packages/stopiq_transport/test/demo_login_test.dart`
- `scripts/check-all`
- `scripts/check-all.cjs`
- `scripts/demo/seed.cjs`
- `scripts/demo/session.cjs`
- `docs/evidence/b5/` — screenshots, app-scoped logs, build/check summaries and synthetic-account verification.

### VidyaNexusTheApp

- `docs/stopiq/B5_REPORT.md`
- `AGENTS.md`
- `scripts/stopiq/b3-postgres.test.cjs`
- `scripts/stopiq/b5-discovery.test.cjs`
- `scripts/stopiq/b5-drill.cjs`
- `server/neon-api/src/stopiq/access.js`
- `server/neon-api/src/stopiq/discovery.js`
- `server/neon-api/src/stopiq/routes.js`
- `server/neon-api/src/stopiq/store.js`

