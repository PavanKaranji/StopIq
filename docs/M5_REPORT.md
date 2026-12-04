# M5 delivery report — 2 December 2026

M5 completes admin operations, reports and operational polish. No VidyaNexus cutover, production deployment, production migration or real push send was performed. [OPERATIONS.md](OPERATIONS.md) contains the configuration, local demo commands, data inventory and failure-recovery instructions.

## Delivered

- Scoped vehicle/document CRUD, expiry reminders, staff/phone driver onboarding and immediate cached-token revocation; route creation/editing/cloning with AM/PM map stops, capacity checks and snapshot reconciliation.
- Paginated student assignment with ERP class filtering, unassigned students, previewed conflicts, command replay protection and serialized ERP StudentTransport writes. A separate M5 host connector patch leaves all ERP master tables unchanged.
- Bounded live fleet, SOS/stale/late highlighting, history filters/replay/boarding/notification audit, incident acknowledgement/resolution and append-only notes. M3 recorded-route and stop-override approvals remain reachable.
- Seven CSV/PDF report types, English/Kannada headers and embedded Kannada font, expiring private Storage links, trip facts and daily aggregate job. Admin-only 30/7-day document reminder events reuse the M4 outbox.
- Parent child history/timeline and office/driver contact policy; driver pre-trip roster, ERP photo display, per-stop counts and end summary. New labels are English/Kannada. Large-text layouts wrap, action targets are at least 48dp, and tested action/body colors meet 4.5:1 contrast.
- Default 90-day raw-GPS retention with dry-run, save-before-delete compaction and retry safety; scoped privacy export/pseudonymisation, source suppression and optional guardian access revocation. Parent live reads remain active-trip-only.
- Emulator fixture: 41 students including one unassigned, 90 trips/30 days, expiry/overcapacity/stale/SOS/document examples and a retention candidate. Runtime screens do not substitute sample data.

## Verification

- Functions lint/build and Data Connect syntax/contract checks pass.
- **50 emulator tests pass**: the existing 38 regressions plus twelve M5 tests covering exact aggregate totals, CSV/PDF/signature behavior, retention/dry-run/retries, local-date expiry deduplication, assignment conflicts/locking/idempotence, new Firestore/Storage/RTDB rules, active-trip driver deactivation, incident audit, student/guardian privacy suppression and revocation, route validation and frozen PM route/photo snapshots.
- Authenticated M5 HTTP callable smoke passes: real emulator JWTs, CRUD/route sync, roster/fleet, child history isolation, Kannada CSV/PDF downloads and expiry, contact masking and cached-token deactivation.
- Shared package: clean analysis and **19 tests**, including seven new localization/accessibility/parent-history and AM/PM route tests. App: clean analysis and **15 tests**; existing route assertions reflect the new admin home and full driver/parent home tests use 200% text on a 390dp surface.
- Web release compilation passes after aligning the FlutterFire dependency family. The old Auth/Messaging/Storage web pins did not compile against the resolved Core web interop.
- Android debug compilation passes in an isolated local checkout. Unsigned iOS Simulator compilation also passes (Firebase iOS SDK 11.13.0).

Builds use `/tmp/stopiq-m3-native` and an isolated Flutter config to avoid the workspace's iCloud metadata and unrelated global build-directory setting. Compilation is not a physical-device or real-key Maps result. Tests use emulator dry-run notifications; FCM accepted counts do not imply device delivery.

Final backend verification on 2 December used an identical source/lockfile copy in `/tmp/stopiq-m5-backend` for the 50-test emulator suite. After restoring the workspace's generated dependencies with `npm ci`, lint/build/contracts and the authenticated HTTP smoke also passed directly from the workspace. The dependency lockfile was unchanged by that repair.

## Files changed

This workspace has no Git metadata for an authoritative diff. The M5 implementation inventory is:

- `functions/src/operations/{admin,common,erp,lifecycle,reports,report_labels,triggers}.ts`; `functions/assets/NotoSansKannada.ttf` and OFL licence.
- `functions/src/{index,transport}.ts`, `functions/src/erp/sync.ts`, `functions/src/notifications/{domain,service,triggers}.ts` for guards, AM/PM schedules, suppression and reminder integration.
- `functions/test/operations.test.cjs`, updated `functions/test/transport.test.cjs`; `functions/scripts/{seed-operations,operations-smoke,check-dataconnect}.cjs`; Functions package/lock/TypeScript configuration.
- `firestore.rules`, `firestore.indexes.json`, `database.rules.json`, `storage.rules`.
- `packages/stopiq_transport/lib/src/operations/{screens,strings}.dart`, `test/operations_test.dart`, package manifest/lock.
- Shared admin dashboard/manage/fleet screens and bounded providers/repository; router; parent home; driver home/students/roster sheet and attendance providers; student model; shared fleet map camera; theme, button and status-pill widgets.
- `mobile/lib/main.dart`, `mobile/web/index.html`, `mobile/tool/build_web.py`, app package/lock and widget tests; updated iOS dependency lock/registrants as generated by the native build.
- `integrations/vidyanexus/m5-operations/{README.md,operations.gql.template}`.
- `docs/{M5_REPORT,OPERATIONS,DECISIONS,INTEGRATION,RUNBOOK,STOPIQ_STATUS,DEVICE_TEST_PLAN,RELEASE_CHECKLIST}.md`.

## Configuration needed

Merge and compile the M5 staff/link connector in VidyaNexus and enable the readiness flags only after host tests. Configure Storage bucket/IAM signing, Scheduler/Eventarc/PubSub, deployed rules/indexes, office/contact policy and time zone, retention policy and verified privacy-request workflow. Admin web needs Firebase web options, an authorized origin and a restricted Maps JavaScript key; native keys/signing and M4 APNs/FCM console configuration remain required. Exact commands and settings are in OPERATIONS.md and INTEGRATION.md.

## Not verified and remaining P0 release gates

1. Host VidyaNexus connector/schema/IAM and real staff/identity mapping, including atomic link writes and the privacy source/backup workflow. No host repo or production access was used.
2. Production Storage signing/expiry/CORS, deployed composite indexes, scheduled-job behavior, realistic load/read costs and operational monitoring/recovery. Local signatures exercise capability handling, not production IAM.
3. Physical Android/iOS GPS reliability, native document picking, actual-key Maps, OTP onboarding, revocation while tracking, APNs/FCM lifecycle and emergency-delivery matrix after FlutterFire alignment.
4. TalkBack/VoiceOver, keyboard navigation, long names/photos on real devices and visual Kannada PDF review. Automated contrast/scaling checks do not replace these.
5. Institutional decisions for summary/notification/audit retention, verified erasure requests, incident free-text review, shared ERP/Auth deletion, backups and previously downloaded exports.

Production cutover/deployment remains a separately authorized future milestone. M5 stops here.
