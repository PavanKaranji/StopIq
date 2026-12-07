# B3.1 — immediate revocation and Firebase emergency cutoff

Scope: B3.1 only, 7 December 2026. Node 22.23.5, local PostgreSQL 16.16 and `demo-stopiq` emulators. No cloud, Neon, deployments, downloads or real credentials. Existing B3 changes are preserved. All runtime enablement flags remain OFF by default.

## Changes

**ERP:** migration `024_stopiq_revocation_nudge.sql` adds a trigger on the existing StopIQ outbox. Identity events call PostgreSQL NOTIFY with an empty payload. PostgreSQL delivers notifications only after transaction commit and discards them on rollback. Driver/parent revocations, guardian changes, role changes and session revocations therefore share the same path; unchanged ERP mutation routes need no special callback. Rollback SQL removes only this trigger/function.

The worker's new `wakeup.js` listener wakes an independent, bounded identity-event delivery lane. It uses the existing signed envelope, SKIP LOCKED claim, two-minute lease, event ID, retry/backoff and dead-letter state. It does not bypass idempotency or acknowledge before processing. A notification arriving while delivery is busy schedules a trailing drain. Startup/reconnection drains committed rows, and the existing five-second poll remains the fallback. A failed immediate HTTP attempt does not undo the committed ERP revocation. The outbox is durable; NOTIFY is only a nudge.

**StopIQ:** `transportEmergencyRevoke` is an App-Check-gated callable behind `STOPIQ_ACCESS_ENABLED=true`. It requires a current `transport_admin` grant and a target in the same tenant **and branch**. Targets are B3 bridge identities (`vn_…`); legacy identities remain outside this B3 integration path. The function requires `{uid, reason}`, with reason one of `safety`, `access_compromised`, `staff_revoked`, `other`.

It writes an internal persistent emergency record in named Firestore `transport`, immediately invalidates the Firestore grant, cuts the RTDB grant, installs an independent RTDB denial marker, clears transport custom claims, and calls Firebase Admin `revokeRefreshTokens` for the target and linked phone identity. Existing unrelated host claims are preserved. Role/scope checks, input validation and an audit record prevent arbitrary cross-tenant or cross-branch targeting.

Firestore/RTDB rules, callable access checks and identity mint transactions honor the emergency marker. A delayed exchange or outbox callback cannot erase it or reopen data access. Notification recipient authority also honors the marker, so a delayed identity sync cannot resume private transport notifications. Existing signed report URLs are bearer capabilities and are not retroactively recalled by this action. Direct Storage access for B3 `vn_` identities was already denied.

Provider cutoffs are attempted independently. If a provider fails, the callable returns retryable `unavailable` and leaves `status: blocking`; retrying the same target finishes outstanding work. Successful completion records `status: complete`. A missing/deleted phone identity is already revoked. The function never clears a block; lifting an emergency block requires a separately reviewed operator recovery, not ordinary ERP regrant. Keep another admin available if revoking your own account.

## Typical and worst-case latency

Measured values and raw samples are recorded in [b31-revocation-latency.json](evidence/b31-revocation-latency.json). Ten samples per path use nearest-rank p50/p95; p95 equals the maximum for ten samples. They are local measurements, not a cloud SLA.

- Normal path: commit → NOTIFY → worker claim/sign/send → StopIQ signed receiver → current ERP identity → Firebase invalidation → cached RTDB token denied. The rehearsal uses real local PostgreSQL, the actual signed receiver/bridge and emulators. It does not deploy Functions or contact ERP production.
- Immediate HTTP failure: the event remains pending with `receiver_503`, ERP stays revoked, and existing backoff/polling retries it. First retry backoff is 5–9 seconds, followed by up to one five-second poll interval under a healthy, unloaded worker. Each attempt has a five-second HTTP timeout. Receiver work may have completed even when its HTTP acknowledgement was lost; replay remains idempotent.
- Lost nudge or disconnected listener: the poll normally discovers eligible work within five seconds. LISTEN reconnect retries every five seconds. A claim held by a crashed worker is reclaimable after its two-minute lease, plus polling/processing. These are scheduling bounds under healthy dependencies, not guaranteed end-to-end bounds under backlog or outages.
- Sustained outage: **no finite delivery or emergency-completion bound**. Backoff caps at 3,600 seconds plus 0–4 seconds jitter; after 12 attempts the existing worker retains a dead-letter record requiring operator redrive. It never silently deletes the event. NOTIFY being unavailable does not replace or erase the durable record.
- The already-issued transport grant still has at most 300 seconds remaining as a last-resort fallback. This is not claimed as a hard SQL-commit-to-denial maximum: an exchange already past its final ERP read may finish later during a partition. The post-commit nudge and independent emergency barrier reduce reliance on that fallback. Emergency block installation is checked transactionally by minting and directly by Firebase rules.
- A partial emergency call is not a success: some stores may still be awaiting cutoff. Retry until `complete`. Once both persistent barriers are installed, cached tokens and concurrent renewal cannot regain access, regardless of ERP/outbox availability.

## Configuration and invocation

Apply migration 024 after 020–023 in an authorized local/staging database; use its rollback first when rolling back the integration. No migration was run remotely here. Keep the existing `STOPIQ_ENABLED` and `STOPIQ_OUTBOX_DELIVERY_ENABLED` gates; this change does not enable delivery. The listener holds one dedicated session from the existing PostgreSQL pool. LISTEN needs a session-capable connection; transaction-pooling proxies do not provide this guarantee. Verify the selected staging connection mode and pool capacity without copying a production DATABASE_URL. A lost listener remains safe because polling continues.

Emergency invocation from an already authenticated same-branch transport admin:

```dart
await FirebaseFunctions.instance.httpsCallable('transportEmergencyRevoke').call({
  'uid': 'vn_<transport-subject-uuid>',
  'reason': 'safety',
});
```

No admin UI, maps, GPS, login flows or other features were changed. The B3 offline queue continues buffering while server writes are denied. No cloud enablement or deployment is authorized by this report.

## Reproduce locally

Build/lint with installed Node 22 in `StopIq/functions`. Run `npm run test:emulators` for the full existing suite and emergency tests. For the full SQL-to-Firebase latency drill, use cached emulators:

```sh
cd ~/dev/StopIq/functions
export PATH=/opt/homebrew/opt/node@22/bin:$PATH
export JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home'
FIREBASE_CLI_DISABLE_UPDATE_CHECK=true node node_modules/firebase-tools/lib/bin/firebase.js emulators:exec \
  --config ../firebase.emulators.json --project demo-stopiq --only auth,firestore,database,storage \
  'STOPIQ_B31_EMULATORS=true node /Users/pavankaranji/dev/VidyaNexusTheApp/scripts/stopiq/rehearse-b3.cjs'
```

The runner accepts only loopback emulator hosts and demo-stopiq, creates its own temporary PostgreSQL cluster, and stops it afterward. It never reads real environment files or database URLs. Without `STOPIQ_B31_EMULATORS=true`, the same runner measures only delivery to a signed synthetic receiver; the evidence boundary distinguishes these runs. Failure/lease/backoff tests are `scripts/stopiq/b31-worker.test.cjs`. Existing ERP tests still run with flags OFF and ON via `verify-existing.cjs`.

Live Render connection behavior, cloud latency/backlog, production key/IAM/App Check bindings, real device UX and emergency recovery procedure execution remain unverified.

## Verified results — Node 22.23.5

| Local path (10 samples each) | p50 | p95 / observed maximum |
| --- | ---: | ---: |
| ERP COMMIT submission → signed receiver → cached RTDB token denied | 30.9 ms | 110.0 ms |
| Emergency invocation → cached RTDB token denied | 15.7 ms | 22.6 ms |

A forced immediate HTTP 503 recovered through the durable retry in **8.67 seconds**. Tests confirm no delivery before commit, no delivery after rollback, and pending/error state after the failed attempt. This observed maximum is not a worst-case SLA; outage/lease limits are described above.

| Verification (all JavaScript run on Node 22.23.5) | Result |
| --- | --- |
| Full StopIQ Functions/rules/emulator suite | 86/86 pass |
| ERP API/signing/contract and worker tests | 30/30 pass |
| Real local PostgreSQL B3 and B2.1 regression | 9/9 + 12/12 pass |
| Existing ERP tests, flags OFF | 167/167 pass |
| Existing ERP tests, flags ON | 167/167 pass |
| Additional web fee regression and API structural checks | Pass in both flag states |
| Functions build and lint | Pass |
| OpenAPI structural check | 18 operations pass |

The PostgreSQL suite includes the actual StopIQ HTTP gateway against the local ERP API, the real signed outbox receiver, and forward/rollback migration rehearsal. Emergency tests cover default-off behavior, role/tenant/branch denial, cached-token cutoff, re-exchange denial, delayed invalidation, partial Auth lookup/revocation failure and retry. Worker tests cover default-off, backoff/dead-letter behavior and claim-lease predicates. Flutter code was unchanged in B3.1; Flutter tests/analyze were not rerun for this increment.

## Files changed in B3.1

StopIQ: `functions/src/erp/emergency.ts`, `bridge.ts`, `authority.ts`, `functions/src/index.ts`, `firestore.rules`, `database.rules.json`, `functions/test/erp-emergency.test.cjs`, `functions/scripts/check-erp-contract.cjs`, `docs/ERP_CONTRACT.md`, `docs/erp.openapi.json`, this report and the evidence JSON.

VidyaNexus: `server/neon-api/migrations/024_stopiq_revocation_nudge.sql` and its rollback; `server/neon-api/src/stopiq/wakeup.js`, `worker.js`, `store.js`; `scripts/stopiq/b31-worker.test.cjs`, `b31-drill.cjs`, `b31-firebase-receiver.cjs`, `b3-postgres.test.cjs`, `local-postgres.test.cjs`, `migrate-local.cjs`, `rehearse-b3.cjs`; `docs/stopiq/B3_1_REVOCATION.md`. Existing accepted B2/B3 working-tree changes are not part of this increment.
