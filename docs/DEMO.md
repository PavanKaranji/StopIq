# B4 — one-command local end-to-end demo

This demo uses **demo-stopiq**, a fresh local PostgreSQL cluster, the real VidyaNexus ERP API, its signed durable outbox worker, and Firebase emulators including Functions and Pub/Sub. All data is synthetic. No deployment, Neon connection, real service credential, SMS or FCM send is needed. Integration flags are ON only in the child-process environment for this run; repository defaults remain OFF.

## Start, inspect, stop and reset

Run from the StopIq checkout on `stopiq-integration`, with the VidyaNexus checkout alongside it:

```sh
cd ~/dev/StopIq
./scripts/start-demo
./scripts/start-demo --status
./scripts/stop-demo
./scripts/start-demo            # fresh seed after a stopped run
./scripts/reset-demo            # stop, erase only this owned fixture, start fresh
```

`start-demo` builds Functions using installed Node **22**, checks that its ports are free, creates a fresh database, applies existing ERP migrations, seeds, waits for signed outbox delivery, and starts the existing React admin app. It returns only after the data/login checks pass. Initial startup can take several minutes while the outbox drains; logs and synthetic credentials are under `/tmp/stopiq-b4-<your numeric uid>/` with owner-only permissions. Startup is idempotent while already running. A start after stop creates fresh fixtures; emulator memory is not persisted. Copy evidence elsewhere before reset if needed. `STOPIQ_ERP_REPO=/absolute/path/to/VidyaNexusTheApp` overrides the sibling checkout path.

Required **already installed** tools/caches: Node 22 (`/opt/homebrew/opt/node@22/bin/node`, or Node 22 on PATH), PostgreSQL tools in `/opt/homebrew/bin`, Java 21 from Android Studio, both repos' Node dependencies, Firebase emulator JARs/UI/PubSub in `~/.cache/firebase/emulators`, and Flutter dependencies for app work. Scripts never install dependencies. Generated signing keys expire after 24 hours; use `reset-demo` for a new session. Machine sleep/long pauses can expire startup or grant deadlines; reset the fixture if startup timed out. Missing tools/caches or occupied ports are errors, not permission to download or stop an unrelated process.

| Service | Local address/port |
| --- | --- |
| PostgreSQL, fresh `stopiq_demo` DB | `127.0.0.1:55432` |
| ERP API, `/healthz` | `127.0.0.1:4100` |
| ERP React admin | `http://127.0.0.1:5173/transport-access` |
| Demo control/health (always loopback) | `127.0.0.1:4199/health` |
| Auth / Functions | `9099` / `5001` |
| Firestore, named DB `transport` / RTDB | `8080` / `9000` |
| Storage / Pub/Sub | `9199` / `8085` |
| Emulator UI | `http://127.0.0.1:4000` |
| Hub / logging / Firestore UI websocket | `4400` / `4500` / `9150` |

The control endpoint reports TCP health and owned child-process status. PostgreSQL remains loopback-only even in LAN mode. Stop signals only processes owned by this supervisor; it never kills whichever process happens to occupy a port. A crashed/inconsistent state is reported for inspection rather than deleting an unknown database.

## Synthetic accounts and data lineage

Every ERP password below is **`Demo-local-only-123!`**. Do not reuse it anywhere. Tenant ID is **`00000000-0000-4000-8000-000000000001`**. North branch ID ends **`000000000002`**; South ends **`000000000003`** (same UUID prefix). These are backend fixture identifiers; the sign-in form never asks for them. Generated subject/student/year/class IDs are in the runtime `accounts.json`.

| Account | Where/how to sign in | Branch |
| --- | --- | --- |
| `branch1@demo.stopiq.test` | ERP web, principal acting as branch admin | North |
| `branch2@demo.stopiq.test` | ERP web | South |
| `transport1@demo.stopiq.test` | StopIQ: transport admin, ERP email/password | North |
| `transport2@demo.stopiq.test` | StopIQ: transport admin | South |
| `parent1`…`parent6@demo.stopiq.test` | StopIQ: parent, ERP email/password | North |
| `parent7`…`parent9@demo.stopiq.test` | StopIQ: parent | South |
| `+15555550101`, code **123456** | StopIQ: driver phone auth; route1/bus1 | North |
| `+15555550102`, code **123456** | StopIQ: driver phone auth; route2/bus2 | North |
| `+15555550103`, code **123456** | StopIQ: driver phone auth; route3/bus3 | South |

The installed Auth emulator has no Firebase Console test-number binding. The **local launcher only** wraps its in-memory code generator for these three numbers. Codes still pass through `sendVerificationCode` → `signInWithPhoneNumber` → phone proof verification → ERP grant check → signed assertion → transport custom token. Installed dependencies are untouched. No fixed code or bypass is added to production Functions. Phone codes are never sent as SMS.

Seed lineage:

1. Bootstrap only the organization, two branches and branch principals in the fresh ERP schema. Install a generated, hashed, scoped service credential and generated purpose-separated signing keys. Synthetic password setup is local SQL because no email service is configured.
2. Use the **existing guarded HTTP mutations** for two academic years, two classes, two transport-admin ERP users, nine guardian users and **40 students** (26 North, 14 South). No `_erpFixtures` or fabricated student snapshots are used.
3. Use the actual access API to grant transport admins and register **three driver phones**. Bootstrap the reviewed route-stop catalog; use the actual transport-assignment API for all students. Automatic guardian grants and durable outbox rows commit in the real assignment transaction.
4. StopIQ owns routes/vehicles/history: seed **three routes, two ordered stops each, three vehicles** directly into the emulator's named transport DB. Deliver the signed ERP outbox through the real Functions receiver and HTTP gateway to build the student snapshots. Startup drains the bulk seed serially using the real worker claim/sign/send/settle implementation, waits for all rows to be delivered, then enables the normal post-commit listener and polling worker.
5. Import **90 completed historical trips** (one per route for each of the prior 30 days) and per-child boarding timestamps. Mark them `migratedHistory` so import does not emit new notifications. These histories are synthetic imports, not 90 actual simulated drives. Parent/admin login and token exchange are exercised during startup; synthetic device tokens enable auditable dry-run fan-out.

## Sign-in inputs and troubleshooting

The correct screen is **Welcome to StopIQ**, with **Email | Phone** tabs and a collapsible **Demo accounts** panel. Explicit local-demo mode selects the ERP flow even if the separate access flag was omitted. Identity, role and branch come from the backend.

- Driver 1: **Phone**, `+15555550101`, **Send verification code**, then `123456` and **Verify and sign in**. Driver 3 resolves South; driver 2 offers North/South choices by name.
- Parents/admins: **Email**, the documented ERP email and password. No role, tenant or branch input. Single-scope users continue automatically.
- Branch principals `branch1` / `branch2` are **ERP web accounts only**; they have no implicit StopIQ transport-admin access.

Plain `flutter run` has no ERP configuration and now shows **Demo configuration required** rather than offering a Firebase-only phone login. Use the JSON configuration command below. Stop and rebuild when changing defines; hot reload does not change compile-time flags. A configured startup discards an old unscoped phone-proof session, allowing ERP sign-in; it retains valid scoped sessions and locally buffered GPS. If token inspection is unavailable offline, it leaves the session intact.

The old “Your account has no valid transport scope” error came from the client parsing an ordinary Firebase phone token with no transport claims. The approximately 5 ms `stopiqExchangeDriverPhone` call immediately before initial outbox delivery is the startup readiness probe: `{}` without authorization, expecting `401 invalid_session`. It is not a failed driver login. B5 driver exchange sends a Firebase **phone-proof bearer token** with `{}` to discover choices, then `{scopeKey}` to exchange the selected server-derived scope for a custom token. No bearer token should be copied into logs. Parent exchange also reconciles history: the month-long fixture measured 15–19 seconds, so that one client request allows 60 seconds; ordinary API requests retain their 8-second timeout.

To verify **all 16 documented accounts** against the running synthetic demo (2 ERP principals, 2 transport admins, 9 parents, 3 drivers):

```sh
cd ~/dev/StopIq
/opt/homebrew/opt/node@22/bin/node scripts/demo/check-logins.cjs
```

This checks actual scoped custom-token claims and does not print credentials/tokens. Run on a fresh fixture if you intentionally revoked an account earlier. Results are written to the owned runtime's `login-evidence.json`.

## Drive a route and see notifications

```sh
./scripts/demo-gps                         # driver 1, 61 points, 1.5 seconds/point
./scripts/demo-gps --driver 2              # North route 2
./scripts/demo-gps --driver 3 --end        # South; completes the trip afterward
```

Use **parent1** to follow bus1 or bus2, and **parent7** for bus3. Select a child assigned to the bus being replayed. The simulator uses Firebase phone auth and the actual exchange endpoint, calls `startTrip`, and writes position plus breadcrumbs **as the assigned driver** under RTDB rules. It waits for stop-arrival events, calls attendance/advance-stop, and checks parent reads and inbox permissions. It records ETA changes, event counts and inbox entries to `gps-evidence.json`.

At each stop: approaching → arrived → boarded. There are seven domain events for a two-stop pickup trip left active: one started plus two each of approaching/arrived/boarded. A parent whose children share one stop gets four inbox entries for that route; recipients with children at different stops can see more. `--end` adds trip-ended; parent live location becomes unreadable after completion. The default leaves the trip active for the revoke demo. `--interval` is for local verification and is clamped to at least 500 ms; the default is easier to watch. The simulator refreshes its grant on long runs and stops on denied telemetry; it does not impersonate a revoked driver with Admin SDK writes.

In the parent app, tap the notification bell for the real Firestore-backed inbox. In the transport-admin app open notification delivery/log views. Emulator UI: choose the **transport** database, then `tenants/{tenantId}/branches/{branchId}/notificationEvents` and `users/{parentUid}/inbox`. Delivery rows record `wouldSend`; delivered-to-FCM counts remain **zero** in dry-run mode. No operating-system push banner is expected. ETA is computed by the actual RTDB-triggered Function; no paid routing API is used.

## Mobile app — Android emulator

The debug manifest already permits local HTTP. Explicit local demo builds skip the Google Services JSON task, skip release signing credentials and leave the Maps key empty; Firebase options are the existing fake demo-stopiq options. `STOPIQ_LOCAL_DEMO` enables a **clearly labelled offline route diagram** showing real route, stop and animated RTDB bus coordinates. It makes no Google Maps tile/key request. Normal maps remain unchanged when this flag is absent. FCM client work is disabled in emulator mode; explicit local-demo Android builds also disable native FCM auto-initialization and Analytics collection before Firebase starts. The inbox remains live.

With the demo backend and an already-installed Android virtual device running:

```sh
cd ~/dev/StopIq
./scripts/run-demo-android emulator-5554
```

The launcher verifies local `demo-stopiq` health and automatically runs `adb reverse` for ERP **4100**, Functions **5001**, Auth **9099**, named Firestore **8080**, RTDB **9000**, and Storage **9199** on that device. It uses `config/demo.android.json` with explicit loopback overrides for all client origins. Android loopback reaches the Mac through those forwards; no manual `adb reverse` is needed. Re-run the launcher after reconnecting/restarting the emulator. The JSON file's `10.0.2.2` addresses also work for a direct Android-emulator invocation without port forwarding.

Replace the device ID with one printed by the already-installed `adb devices`. The launcher sets `STOPIQ_LOCAL_DEMO=true` to force Gradle offline before plugin resolution; `--no-pub` prevents package resolution. It refuses to continue if a forward fails. It uses installed Node 22, Flutter and Android SDK tools only. If a tool/artifact is absent, stop and install it yourself in a separately authorized step. Do not run `pub upgrade`, `flutter precache`, SDK downloads or Firebase login for this demo.

## Physical Android phone on the same Wi-Fi

Use a trusted local network. Auth/emulators contain synthetic data and are not a public service. LAN mode deliberately exposes the demo API/emulator ports on local interfaces; stop it when finished. The control server and PostgreSQL remain loopback-only. No router port forwarding or public tunnel.

```sh
cd ~/dev/StopIq
DEMO_LAN_IP=$(ipconfig getifaddr en0)
./scripts/reset-demo --lan "$DEMO_LAN_IP"
cd mobile
STOPIQ_LOCAL_DEMO=true flutter --no-version-check run --debug --no-pub -d YOUR_USB_DEVICE_ID \
  --dart-define=APP_ENV=dev \
  --dart-define=USE_FIREBASE_EMULATORS=true \
  --dart-define=STOPIQ_LOCAL_DEMO=true \
  --dart-define=STOPIQ_ACCESS_ENABLED=true \
  --dart-define=EMULATOR_HOST="$DEMO_LAN_IP" \
  --dart-define=STOPIQ_ERP_ORIGIN="http://$DEMO_LAN_IP:4100" \
  --dart-define=STOPIQ_EXCHANGE_ORIGIN="http://$DEMO_LAN_IP:5001/demo-stopiq/us-central1"
```

If Wi-Fi is not `en0`, obtain that interface's RFC1918 address from macOS network settings. `--lan` accepts only an address assigned to this Mac. Flutter's HTTP exception is restricted to the explicitly configured private emulator host, with both demo/emulator flags and dev environment; other HTTP hosts remain rejected. Allow local inbound traffic in the Mac firewall yourself if prompted. Open `http://MAC_IP:4100/healthz` on the phone before launching. USB is for installing/debugging; app data uses Wi-Fi. No physical-phone or iOS run is claimed without device evidence.

## ERP and emergency revocation

Run GPS first and leave the trip active. Do not run two GPS producers for the same driver/trip.

**Manual ERP screen:** sign into `http://127.0.0.1:5173/transport-access` as `branch1@demo.stopiq.test`. Run the observer, then promptly click **Revoke** beside the driver for the latest replay and confirm:

```sh
./scripts/demo-revoke --watch
```

The observer checks a cached Firebase token until reads are denied and verifies that re-exchange also fails. Complete the click within four minutes so ordinary five-minute grant expiry does not masquerade as revocation. Watch elapsed time includes operator time. Parent/driver apps should lose authorized live reads/writes; the exact visible error/login transition still needs device verification. Locally buffered driver GPS is retained. Parents are auto-granted from assignments, so their removal follows removal of their final active assignment or ERP deactivation; do not use the driver grant UI to override that policy.

**Repeatable API action:** `./scripts/demo-revoke` invokes the same real ERP grant endpoint as the screen for the latest replay driver. **Emergency:** start a fresh trip on another still-active driver, then run `./scripts/demo-revoke --emergency`. This signs in the seeded same-branch transport admin and calls `transportEmergencyRevoke`; it verifies cached-token denial and renewal denial. The emergency block persists even if ERP regrants access. Reset the synthetic fixture to restore all accounts. These scripts do not change ERP/Firebase data outside the managed local demo.

Typical local cutoff should be seconds. An outage has no finite delivery bound; the durable outbox/retry and existing grant lease remain as documented in `B3_1_REVOCATION.md`. Neither “app instantly shows login” nor zero-delay revocation is asserted from an HTTP rule test alone.

## What you should see

- **Branch admin (ERP web):** North/South scoped students, active guardian capabilities, registered drivers and transport admins; revoke a driver and see the row change to Revoked.
- **Transport admin (StopIQ):** two North buses or one South bus according to the signed-in branch, routes/rosters and 30 days of history; active bus on the local route diagram; notification event/delivery logs with dry-run counts.
- **Parent:** only assigned children; switching child selects that child's bus; position and ETA change during GPS replay; the bell shows started/approaching/arrived/boarded entries; historical trip timestamps are available. No live location after trip end.
- **Driver:** fixed-code phone sign-in resolves the ERP phone grant; only the assigned vehicle/route and student roster; replay drives the live trip. Do not start native GPS capture alongside the simulator. After revocation, upload/read denial; device-local buffering is not erased.

## Verification and limitations

See `docs/evidence/b4/` for synthetic evidence. The verification totals below were run on installed Node 22.23.5 (JavaScript) and the installed Flutter SDK. Initial rehearsal caught a source-path error, seed enrollment order, too-fast replay hiding ETA updates, and a normalized-argument gap in the Node network guard; these were fixed before final verification. The first ERP browser smoke used the repository stylesheet's external font import; the final demo server strips remote CSS imports and uses a restrictive CSP. No real credential, Neon database or cloud project was used.

Local tests verify the API → PostgreSQL → signed outbox → Functions → Firebase rules path, phone-code exchange, parent REST-authorized position/inbox reads, GPS/ETA/notification triggers, ERP UI revocation, and emergency revocation. A browser view of the ERP screen is distinct from a physical mobile-app run. No Android device was attached during the initial check. Physical screen-off GPS, native OTP UI, mobile visual behavior, LAN/firewall reachability and iOS ATS/permissions require user/device rehearsal; no cloud latency or real push delivery is claimed.

### Recorded checks (7–8 December 2026)

| Check | Result |
| --- | --- |
| Functions build / ESLint / emulator suite | Passed; 87 tests (includes phone-grant denial regression) |
| Existing ERP suite, integration flag OFF / ON | 167 / 167 passed |
| ERP integration + worker tests | 30 passed |
| Local PostgreSQL B2.1 / B3–B3.1 tests | 12 + 9 passed |
| Shared Flutter analyze / tests | Clean; 29 default + 29 demo-enabled |
| Mobile Flutter analyze / tests | Clean; 16 passed |
| Demo isolation, CSS and error-status tests | 5 passed on Node 22 |
| OpenAPI structural check | 18 operations passed |
| Android offline Gradle configuration | Passed; APK build not run |
| Start, reset, repeated start, stop | Passed; corrected stylesheet compiles before ready; owned listeners closed after stop |
| ERP web | Login, branch-scoped list, Revoke confirmation and Revoked state verified |
| Final ERP-screen revoke | Cached denial 270 ms after recorded revocation timestamp; explicit renewal denial; 7.35 s observer duration includes operator time |
| Auth emulator phone code | Fixed code accepted; wrong code rejected |
| Completed South trip | 61 points; 8 events; 8 inbox rows; parent live read denied after trip end |
| Driver 2 GPS | 61 points; changing ETA; 7 completed events; 4 parent inbox rows |
| ERP API revoke, earlier fixture | Cached token denied in 338.5 ms |
| Emergency revoke, fresh fixture | Cached token denied in 1074.8 ms; re-exchange explicitly 401/403 |

Revocation measurements include admin authentication and request processing and are single local samples, not latency guarantees. An earlier fixture returned HTTP 503 at parent identity exchange; it did not reach GPS replay. After reset, the same parent exchanged successfully and driver 2 completed the full replay. The original 503 cause was not established; do not count a dependency error as successful revocation (the demo now requires explicit 401/403 for renewal denial).

### Files changed for B4

Only StopIq was edited; VidyaNexusTheApp remains unchanged.

- `scripts/start-demo`, `stop-demo`, `reset-demo`, `demo-gps`, `demo-revoke`: executable entrypoints.
- `scripts/demo/{cli,common,supervisor,erp,firebase,web,health,network-guard,offline-css,seed,session,gps,revoke,policy.test}.cjs`: owned lifecycle, isolation, real-path synthetic seeding, simulator, revocation and tests.
- `packages/stopiq_transport/lib/src/integration/{local_demo,erp_session}.dart`: explicitly gated private emulator-host access and local phone-auth configuration.
- `packages/stopiq_transport/lib/src/maps/{transport_map,local_route_diagram}.dart` and `test/local_demo_test.dart`: offline real-coordinate route diagram and tests.
- `functions/src/erp/access.ts`, `functions/test/erp-access.test.cjs`: preserve ERP phone-grant HTTP 403 as a non-retryable client denial; upstream credential failures and outages remain retryable dependency errors.
- `mobile/android/{settings.gradle.kts,app/build.gradle.kts}`: local-demo offline build and no real Firebase/Maps/signing files.
- `docs/DEMO.md`, `docs/evidence/b4/`: runbook and synthetic verification records; no keys, bearer tokens or runtime configuration copied.

The final real ERP-screen revocation rehearsal exposed an existing error mapping: ERP HTTP 403 for a removed phone grant became StopIQ HTTP 503. Cached-token rules already denied access, but the client would treat renewal as a temporary outage. B4 adds a narrow mapping at the phone exchange boundary, with tests that a 403 is a denial while upstream 401/503 remain dependency failures. The repeated real-screen rehearsal passed both cached-token and explicit renewal denial after this fix.

All native-app visual claims remain unverified: no attached Android device, no APK run, no parent/driver app session, no physical Wi-Fi/firewall test, no iOS build. The route diagram substitutes for map tiles only in explicit local-demo mode; this is not a Google Maps validation. The backend verifies authorized parent reads and inbox entries, not that a phone rendered them. Real GPS background operation, real SMS, APNs/FCM, production hosting and production latency were not exercised.

### Login regression verification

With the existing local demo, `+15555550101` / `123456` plus the North tenant/branch returned HTTP 200 and a transport custom token. An authenticated exchange without scope returned 422; the unauthenticated readiness probe returned 401. The raw phone identity had no transport claims, reproducing the client parser failure.

The account check passed all 16 documented identities (14 scoped StopIQ identities plus two ERP-only branch principals), on Node 22.23.5. Seven added Flutter regression tests cover raw-phone recovery, preserving scoped/offline sessions, exact request scope, demo-flow selection, form inputs/branch selection, and parent exchange latency. Shared suites pass 36 tests both with default flags and with local-demo flags; mobile passes 16. The demo APK builds offline. No Android device was attached, so native UI tapping remains unverified; these results combine widget tests and the real local HTTP/Auth pipeline. Flutter 3.50 Material deprecation infos remain in analysis; no analyzer errors/warnings were found.


## B4.3 native Android startup and sign-in verification

The prior sections' “no device attached” statements describe earlier runs. On 8 December 2026, the running Android emulator `emulator-5554` was used to build, launch and sign in as North parent1, transport1 and driver +15555550101 / 123456. All three reached their role home screens. [Evidence and exact observed states](evidence/b4/B4.3.md) include four screenshots and app-process logcat. Parent and driver screenshots show inactive trips, not live movement.

Bootstrap now creates the default Firebase app with explicit fake `demo-stopiq` options before configuring Auth, named `transport` Firestore, Functions, RTDB and Storage. This avoids the installed Firestore SDK's internal default-app lookup. Native FCM auto-init and Analytics collection are disabled in explicit local-demo Android builds. Shared tests pass 38 cases with both default/demo flags, mobile tests pass 16; analysis has no errors/warnings but retains 47 shared and 2 mobile pre-existing infos. Functions build/lint pass on Node 22.23.5.

## B5 credential-only sign-in

The Email tab takes only email/password; the Phone tab takes only number/code. Do not enter tenant, branch or role IDs. ERP grants supply identity and access. Expand **Demo accounts** to prefill an account. Parent `parent1@demo.stopiq.test` and admin `transport1@demo.stopiq.test` use `Demo-local-only-123!`; driver `+15555550101` uses `123456` and opens North directly. Existing South accounts also resolve automatically. The branch-admin ERP accounts administer access in the ERP web app; they are not implicitly transport-admin accounts.

`+15555550102 / 123456` is registered in both North and South by the guarded ERP path. It shows a named chooser; North has Driver 2's assigned bus, South is a cover-driver grant with no assigned bus. The last selected choice is marked on the next chooser. Under Profile, tap the school card to switch; finish any buffered/live trip before selecting another scope. No real phone numbers or messages are used.

After updating B5 code, stop/start the owned demo so the ERP process reloads new routes and the synthetic seed includes the multi-scope registration. Old emulator credentials/session tokens are invalid after reseeding; sign out and sign in again. `./scripts/run-demo-android emulator-5554` keeps the documented automatic adb reverse setup. Plain `flutter run` without integration configuration intentionally shows the setup screen; the access flags remain OFF by default.
