# M6 load and failure rehearsal — 2 December 2026

The local run uses **20 buses, 600 synthetic students/guardian identities**, real named Firestore/RTDB emulator stores and actual TelemetryService/NotificationService implementations. It invokes handlers in-process with bounded worker pools. Fixture/telemetry writes use Admin SDK; authorization is exercised separately by rules tests and authenticated smoke. No real FCM sender can be reached. This is a load/recovery diagnostic, **not a benchmark of deployed Functions, App Check, cellular networks or Pub/Sub**.

## Measured local result

Evidence: [m6-load.json](evidence/m6-load.json). Twelve batches, nominal 5-second spacing, 55.15 seconds from first to last batch:

| Measurement | Observed |
|---|---:|
| Atomic GPS updates | 240 (480 position+breadcrumb child writes) |
| Target steady GPS rate | 4 atomic updates/s (20 buses / 5 s) |
| Observed window child-write rate | 8.70/s; endpoint-inclusive window is 55.15 s |
| RTDB write p95 | 23.64 ms |
| ETA handler calls / p95 | 240 / 126.10 ms |
| Position event-detection calls / p95 | 240 / 89.35 ms |
| Trip-start handler calls | 20 |
| Fan-out calls / p95 | 60 / 431.39 ms |
| Dry-run send calls / p95 | 1,800 / 79.86 ms |
| Domain events / deliveries | 60 / 1,800 |
| Durable outbox backlog peak / final | 1,800 / 0 |
| Oldest outbox age just before drain | 0.94 s |
| Handler transient retries / real pushes | 0 / 0 |

Deployed function invocation counts/latency and **actual Pub/Sub backlog are not measured** (null in JSON). Handler counts above are measured local calls. The peak exercises start/approach/arrival fan-out, not a new claim of every full-trip event; the separate notification integration smoke exercises the full trip sequence/replay.

The initial run failed with Firestore DEADLINE_EXCEEDED while notification audit transactions held read locks on all recipients. A first change still contended on pessimistic event locks. The final implementation reads a consistent delivery snapshot outside a transaction and publishes totals using an optimistic lastUpdateTime precondition, rejecting older readTime snapshots. Terminal delivery retries repair audit totals without resending. The failed observation is retained in `evidence/m6-load-initial-failure.json`; the table above is the successful rerun. No failed run is represented as a throughput pass.

## Repeat locally / stage later

From functions/, with Java 21 available:

```sh
METADATA_SERVER_DETECTION=none npm run test:load
METADATA_SERVER_DETECTION=none npm run test:emulators
METADATA_SERVER_DETECTION=none npm run test:notifications
npm run cost:model
```

The load command resets only its synthetic `rehearsal_school` namespace in a fresh demo emulator. Defaults are 12 ticks/5,000 ms; the script accepts bounded --ticks and --interval-ms for longer local runs. Save each result separately; do not compare a compressed run to real-time cadence.

`functions/scripts/staging-replay.cjs` is provided **but not run**. A release/SRE owner first provisions 20 synthetic active trips and 600 synthetic linked students in a dedicated project ending `-staging`, with tenant/trip IDs prefixed `rehearsal_`, deployed rules/indexes and notification sending disabled. The private manifest has environment, projectId, region, tenantId, branchId, students:600, databaseUrl, adminIdToken, appCheckToken and 20 drivers `{tripId,idToken}`. Tokens are short-lived credentials; never commit the manifest. The runner verifies the health endpoint says sending disabled before each batch, then uses driver JWTs and App Check for RTDB PATCH writes. Use a dedicated staging service account/config with no real-user tokens and keep the global send flag dry. It does not create users, deploy or modify production.

```sh
node scripts/staging-replay.cjs /private/tmp/staging-load.json /private/tmp/staging-result.json
```

Capture Cloud Monitoring request counts/p95 per function, actual subscription backlog/oldest-unacked age, RTDB connections/write load, Firestore read/write counts and billing during that exact window; MONITORING.md lists metrics. Extend to 20 schools only after the single-school run is stable. Real cold-start/scale/concurrency and shared ERP load remain not run.

## Failure drills and expected behavior

| Drill | Local evidence / behavior | Remaining staged check |
|---|---|---|
| FCM outage | Injected server-unavailable response → retry/backoff; before nextAt no call; recovery sends once. No actual FCM invoked | outage/IAM/quota behavior and physical display latency |
| Pub/Sub backlog | Hold durable pending deliveries, then drain; status/idempotency prevent repeated sends | stop/restart real subscriber, inspect oldest-unacked age, permissions/DLQ and operator alerts |
| Driver offline 10 min | Flutter test queues 120 five-second points, failed head retains all, reconnect flushes exact FIFO once | SQLite/process restart and actual airplane-mode/cellular behavior |
| Duplicate trip start | Concurrent same-command starts return the same active trip | real cellular retry and app recovery |
| ERP unavailable | Injected source failure leaves current student snapshot intact and records sanitized dead letter | parent UI while host outage/recovery and midtrip guardian changes |
| Token storm | 100 registrations across 20 devices/5 rotations leave one current token/device | real provider token rotation and large school app-update load |
| Broadcast spam / revoked driver | Existing rate-limit and cached-token rules tests plus nested-claim abuse tests | deployed App Check, rate/monitoring behavior |

## Cost model and hot spots

`cost-model.cjs` records all assumptions and editable rates in `evidence/m6-cost-model.json`: 20 buses/600 students per school, two 60-minute trips/day, 22 school days/month, GPS every 5 s, ETA every 10 s, one guardian device/student, six events/student/trip, 90 days raw GPS. It models read amplification from roster/stop detection and recipient audit, not just position writes.

| Schools | GPS updates/month | Notification device messages/month | Estimated modeled subtotal USD | With 30% contingency USD |
|---|---:|---:|---:|---:|
| 1 | 633,600 | 158,400 | 74.14 | 96.38 |
| 5 | 3,168,000 | 792,000 | 370.68 | 481.89 |
| 20 | 12,672,000 | 3,168,000 | 1,482.73 | 1,927.55 |

These are planning estimates, not quotes or measured bills. No free tiers are assumed. Named Firestore may not receive the single free database allocation. Region-specific Firestore/compute rates must replace the conservative model inputs before approval. RTDB storage/download and invocation rates are based on the published pricing pages; FCM itself has no per-message fee. Excluded: existing ERP SQL/Data Connect baseline, Maps, SMS/OTP, document/PDF Storage, logs, backups, taxes/support and provider minimums. Sources checked 2 December 2026: [Firebase pricing](https://firebase.google.com/pricing), [Firestore billing](https://firebase.google.com/docs/firestore/pricing), [Pub/Sub pricing](https://cloud.google.com/pubsub/pricing). Budget controls are in MONITORING.md.

Hot spots: per-position roster/config/stop reads; per-recipient audit scanning all deliveries; whole-branch ERP sync; scheduler's pending-delivery scan; many guardian listeners/download egress; and concurrency on a single event. M6 bounds position-history reads to the last minute/600 points and removes pessimistic audit locks. Full-trip breadcrumbs remain for history/retention. The current event audit still has O(recipients²) aggregate read amplification across a fan-out; profile and consider asynchronous/sharded aggregation before wide rollout. Do not infer 20-school capacity from this one-school local run.
