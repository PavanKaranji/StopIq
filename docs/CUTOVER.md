> B3 update (6 December 2026): staging/cutover is still not authorized. Use ERP contract 1.1.0-b3 and [B3_REPORT.md](B3_REPORT.md). Migration 023 adds scoped phone registrations and assignment-derived guardian grants; review new `vn_<registration UUID>` history mappings before cutover. Existing ERP users retain their UUIDs. Enable all access flags only after isolated staging verification. Outbox-based revocation is bounded, not an atomic SQL/Firebase transition; resolve any zero-delay requirement before enabling access.

# B1 cutover update — no cutover authorized

The accepted ERP boundary is Neon API + durable outbox + transport-only Firebase identity bridge. Data Connect kit installation is retired. Use [ERP_CONTRACT.md](ERP_CONTRACT.md) and [erp.openapi.json](erp.openapi.json) for the B2 work; do not apply archived connector patches or reuse shared-project claims assumptions.

Cutover remains NO-GO. First implement/verify B2 against synthetic local fixtures; then separately authorize a new isolated Firebase staging project and synthetic ERP environment. Confirm organization→tenant and Neon user→vn_UUID mappings before translating existing trips/guardians. No production project, credentials, database or migration is touched by B1. Validate snapshot revisions, outbox drain/replay and old-scope identity tombstones, then rehearse the existing history migration/rollback using the approved mapping.

New stop conditions: missing ERP service scopes; unsigned/stale/replayed assertions; snapshot revision conflicts; missing identity tombstones; unavailable signing adapter; bridge grant expiry/renewal failure; or absent Node 22 verification. The B1 receivers intentionally refuse cloud execution. Any future rollback must disable bridge issuance/new starts, preserve outbox/history for reconciliation, revoke grants, and return to the school's previous process. Do not reset Neon masters or roll back shared ERP identities.

---

Historical M6 plan follows. Its backup/history safeguards remain reference material; steps prescribing Data Connect/shared-project deployment are superseded above.

# Cutover plan — preparation only

**NO-GO for production today.** M6 changes no production data and authorizes no deployment. The release owner must close GO_NO_GO.md and approve a separate window. Owners: ERP lead, Firebase/SRE lead, school transport lead, privacy officer and mobile release lead.

## Pre-checks and review packet

- Inventory default Firestore collections/subcollections, document counts, active trips, vehicle/route/driver/student IDs, guardians, historical attendance, timezone and timestamps. Unknown roots/nesting must be mapped explicitly; do not silently discard them.
- ERP lead signs school→tenant/branch, legacy student→ERP ID/current guardians, driver UID, bus/route/stop and academic-year mappings. Verify relationships with the merge kit. Finish active trips using the old process; never import an active location grant.
- Back up/export default Firestore, named transport, RTDB and StudentTransport separately, including rules/index definitions and schema revisions. Restore the backup into isolated staging and count/hash it. These backup/restore steps are **not run here**. Assign retention and encryption/key ownership.
- Freeze assignment edits, ERP link writes and new StopIQ trip starts for the window. Snapshot any cross-system revision/outbox position. Keep the school's paper/phone roster operational.
- Keep global `NOTIFICATIONS_DRY_RUN=true` and tenant release config `notificationMode: dry_run`. No real tokens in emulator fixtures. Confirm App Check, project identity, private buckets, budgets, monitoring and on-call contacts before pilot clients are enabled.

## Migration order

1. Merge the additive ERP schema/connector/claims kit; compile and run parity/relationship tests in staging. Apply only approved additive SQL in the separately authorized host process.
2. Provision named Firestore `transport`, RTDB, private Storage and scoped rules/indexes in staging. Restore/export rehearsals must use a dedicated staging project, never the real default database as a test destination.
3. Export a reviewed legacy JSON manifest. Rehearse operational buses/routes/students/config using `migrate-database.cjs`; source remains unchanged. Refuse destination conflicts rather than overwrite.
4. Export historical trips separately using the mapping below; use `history-migration.cjs`. Import completed trip parents before attendance. Do not copy raw location grants, tokens, invites or live positions.
5. Reconcile authoritative ERP snapshots and current relationships. Materialize M5 report facts from imported summaries. Old history must carry `migratedHistory:true`, so importing it cannot emit trip/boarding pushes. Keep historical notifications as an access-controlled archive, not new outbox events.
6. Register scopes, claims, platform configuration and the ERP change publisher. Verify watermark/replay and revocation convergence. Drain/reconcile old notification outbox before enabling M6; new deliveries have tenant/branch fields used by health queries. Do not interpret a health zero as proof that an unmapped legacy queue is empty.
7. Run verification below, then enable one pilot bus under the separate pilot approval. The old process remains available throughout.

## Emulator rehearsal commands (safe to run)

From `functions/`, run `npm run serve`, then set loopback emulator variables as in OPERATIONS.md. No migration script in this repository accepts a production project.

```sh
node scripts/seed-legacy-migration.cjs /tmp/stopiq-legacy.json
node scripts/migrate-database.cjs /tmp/stopiq-legacy.json
node scripts/migrate-database.cjs /tmp/stopiq-legacy.json --apply
# Repeat: every previously created item must be unchanged.
node scripts/migrate-database.cjs /tmp/stopiq-legacy.json --apply
node scripts/migrate-database.cjs --rollback RUN_ID_FROM_OUTPUT
node scripts/history-migration.cjs /tmp/stopiq-history.json
node scripts/history-migration.cjs /tmp/stopiq-history.json --apply
node scripts/history-migration.cjs --rollback RUN_ID_FROM_OUTPUT
```

Review dry-run JSON: `mode`, deterministic `runId`, per-collection source/create/unchanged/conflict counts. History reports trips/attendance/create/unchanged/conflict counts. Save the reviewed manifest hash, output, operator and clock time in the private change ticket. Both apply paths journal created documents; reruns do not duplicate them. Rollback deletes only matching journaled records and reports changed records for manual review. Historical rollback is atomic per trip: changed or newly added attendance preserves the entire trip and its journal for review; it cannot delete the trip parent while retaining changed attendance. Each imported trip is limited to 200 attendance records. Reconcile dependent report facts after a rollback; journals do not undo subsequent application work or ERP writes.

The emulator suite exercises create→repeat→conflict→rollback for operational data and dry-run→history apply→repeat→rollback for history. Real backup restore, multi-store rollback and a production migration executor remain owner gates. Do **not** remove the emulator guard to turn rehearsal code into a production tool. A reviewed production executor must preserve its manifest, create-only conflict checks, journals and hash-protected rollback, plus database backup/PITR and maintenance mode.

## Historical mapping contract

A history manifest has `scope:{tenantId,branchId}`, `mappingVersion`, `students:{legacyId:{studentId,displayName,guardianUids}}`, and `trips:[{legacyTripId,status:'completed',type:'pickup'|'drop',busId,routeId,driverId,startedAt,completedAt,summary:{distanceMeters,durationSeconds},attendance:[{legacyStudentId,stopId,status,boardedAt?,deboardedAt?}]}]`.

Destination trip ID is `legacy_<legacyTripId>`. Timestamps must be reviewed ISO times; do not infer missing timezones or invent distance. Attendance statuses map explicitly to not_boarded/boarded/deboarded/absent. Current ERP guardian mapping controls access; never trust legacy parentId alone. Missing IDs/times, active/inconsistent trips and unmapped statuses block import. Imported geometry/stop punctuality remain empty when the source cannot establish them; the old archive remains the evidence. Raw GPS is separately retained/compacted under the approved policy, not silently exposed to parents. The eight-field StudentTransport link is current-year state, not historical attendance.

## Verification queries and rollback decision

In the named database, compare aggregate counts of `tenants/T/branches/B/{buses,routes,students,trips}` and each imported trip's attendance against the signed manifest. Query `trips where migratedHistory == true` and compare IDs/timestamps/distance/duration hashes; query `notificationEvents where tripId == legacy_ID` and require **zero newly emitted events**. Query active trips and RTDB grants: no imported history may have an active grant. Verify parents can read only their current children, old drivers are denied, other-tenant identities fail, and completed-trip live location is denied. Compare M5 daily/month aggregates with independent export sums. Test 15-minute report expiry and ERP event replay with real staging IAM.

Abort on any mapping/count/hash mismatch, unexpected push, missing guardian isolation, stale ERP watermark, orphan history, rollback conflict or unbounded backlog. Before any pilot new writes, restore named transport/StudentTransport from approved staging backups and restore the previous release's configurations; keep default source untouched. After pilot writes, **do not blindly restore over new attendance**: freeze starts, finish active trips, export new records for reconciliation, disable transport ERP publishing and live-send leases, and revert the school's workflow to paper/phone. ERP master tables and shared Auth accounts are never rolled back/deleted by StopIQ. Record the decision and reconcile new history before reopening either system.
