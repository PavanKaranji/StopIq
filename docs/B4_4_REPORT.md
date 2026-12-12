# B4.4 — Permission-denied listener review

## Findings by role

The pre-fix logs contain 80 warning occurrences across overlapping captures, representing 24 distinct query strings. The complete source, timestamp, query and Firestore rule error are retained in `docs/evidence/b44/listener-warning-inventory.csv`. Repeated lines in captures of the same app session are duplicates.

| Session / listener | Exact query shape in the log | Screen / rule | Classification and fix |
|---|---|---|---|
| Parent | `.../users/{parentUid}/inbox order by -createdAt, -__name__` | Notifications / inbox; `firestore.rules` `match /users/{uid}/inbox` (line 44) requires `uid == request.auth.uid` and a current scope. | The requests occurred just after Firebase sign-out. The rule correctly denied them; retaining the inbox stream was a client bug. Auth-scoped providers now cancel before logout/revocation and are auto-disposed. |
| Parent | `.../students where guardianUids array-contains {parentUid}` | Parent Home children; `reader(t,b)` and `/students/{id}` (lines 25–29, 76–79) require the caller in `guardianUids`. | This was still listening after sign-out/account change. Correct denial, stale-listener bug; listener teardown now precedes sign-out. |
| Parent | `.../buses/bus1` or `.../buses/bus2` (document listener) | Parent Home bus card; `/buses/{id}` (line 69) uses `reader(t,b)`. | Old exact-document listeners survived identity changes and could request a bus no longer readable. Replaced with a guardian-filtered bus query and local ID selection; absent or unrelated buses resolve to `null`. |
| Parent | `.../routes/route1` or `.../routes/route2` (document listener) | Parent Home route; `/routes/{id}` (line 73) uses `reader(t,b)`. | Same stale exact-document listener defect. Replaced with a guardian-filtered route query and local ID selection. |
| Driver | `.../buses where driverId == {driverUid} order by __name__` | Driver Home assigned bus; `/buses/{id}` (line 69), through `reader(t,b)`, requires `resource.data.driverId == request.auth.uid`. | Logged after sign-out, including on account switches. Correct denial, listener cleanup bug; cancellation now precedes sign-out and the providers are scoped/auto-disposed. |
| Driver | `.../routes/route1` (document listener) | Driver Home route; `/routes/{id}` (line 73), through `reader(t,b)`, requires the assigned driver. | Logged after sign-out. Correct denial, stale listener; driver reads are now role-gated and disposed with the auth scope. |
| Driver | `.../students where busId == bus1 and driverId == {driverUid}` | Driver Home roster; `/students/{id}` (line 78), through `reader(t,b)`, requires assigned driver. | Logged after sign-out. Correct denial, stale listener; auth-scoped roster listener now cancels before logout. |
| Driver | `.../users/{driverUid}/inbox order by -createdAt, -__name__` | Driver notifications; inbox rule (line 44) is self-only. | Logged after sign-out. Correct denial, stale listener; same scoped teardown fix as parent. |
| Transport admin | No admin-owned query was denied while the admin scope was active. | Admin Home and Live Fleet; the branch-scoped `admin(t,b)` predicate in `reader(t,b)` allows the active admin. | Warnings visible in the `before-admin-home` and `before-admin-fleet` captures belonged to the previous parent's UID and bus/route/inbox/children listeners, emitted at logout immediately before the admin screen opened. They were inherited client listeners, not an admin rules defect. |

The rule errors were the expected self/guardian/assignment/scope checks: inbox `uid` mismatch at line 44, bus/route/student `reader(t,b)` checks at lines 25–29 and 69/73/78, then the branch catch-all denial. No Firestore or RTDB rule was broadened. The B4.4 rules regression verifies that guardian-filtered collection queries return only the parent's own records, while direct reads of foreign and missing records and an unfiltered collection query still fail.

## Changes

- Added `ScopedListeners`, which awaits cancellation of auth-scoped listeners before logout or token revocation. Providers are auto-disposed and gated by role/scope. A listener error remains visible to the screen instead of being retried invisibly.
- Parent bus, route and active-trip streams now query records filtered by `guardianUids`, then select the child’s expected ID in memory. The trip stream is additionally limited to `in_progress`. A stale or absent ID resolves to empty/null without issuing an exact-document listener for a resource the parent cannot read.
- Driver and admin streams only open for the matching active role; logout/revocation shuts the stream scope down before Auth changes.
- Added a `guardianUids array-contains + status == in_progress` composite index for the parent active-trip stream.
- Added lifecycle/provider tests in `packages/stopiq_transport/test/listener_lifecycle_test.dart` and a named-database rules test in `functions/test/operations.test.cjs`.
- Rules were not changed. `git diff -- firestore.rules database.rules.json` was empty.

## Verification

- Flutter package: `flutter test` — 54 passed. `flutter analyze --no-fatal-infos` — zero errors; existing deprecation info remains.
- Functions: full `npm run test:emulators` with Node 22 and local `demo-stopiq` emulators — build passed; 92 tests passed, 0 failed. The emulator-only B4.4 rule test also passed independently.
- Android emulator `emulator-5554`: captured Parent Home, Transport Admin Home and Driver Home, and a process log after these three role sign-ins. That log has zero Firestore `PERMISSION_DENIED` listener warnings; see `after-fix-roles.log` and the `after-*.png` captures in `docs/evidence/b44/`.
- The three-role native capture predates the final guardian-only query refinement. A second native run was attempted, but the demo supervisor did not reach ready after its local outbox-seed phase, so the final query refinement has emulator-rule and Flutter test coverage but not a fresh native capture.
- Expected local App Check warning: emulator mode intentionally does not activate a real App Check provider, so Firebase Auth logs `No AppCheckProvider installed` and uses a placeholder token. This is separate from Firestore rules and did not cause the listener denials. Production App Check remains a separate Play Integrity/App Attest validation gate; do not register an emulator debug token for this warning.
