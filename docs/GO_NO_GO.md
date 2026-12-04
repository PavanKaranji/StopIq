# Consolidated go/no-go — 3 December 2026

**Production: NO-GO. Real pilot: NO-GO until the applicable gates below close.** M6 is preparation/rehearsal only. Owners are accountable roles; the release owner must assign named individuals and link private evidence. Status vocabulary is exactly **done / not run / blocked**. “Done” applies only to the evidence stated, never an inferred production result. M1–M5 are accepted implementation milestones, not production certification.

| Gate / source | Owner | How to verify | Status |
|---|---|---|---|
| M1 lifecycle/attendance, claims and rules correctness | Backend lead | Current emulator regression suite incl duplicate start/end and negative rules tests | done |
| M2 named database/RTDB plumbing and local migration/rollback | Backend lead | Emulator database counts/hash conflict tests and rollback | done |
| M2/M5 ERP Data Connect compiler, relationships, current-year link and parity | ERP lead | MERGE_GUIDE host mapping, real connector contracts, concurrent relationship changes, SQL diff only additive table | blocked |
| M1/M2 host claims and existing ERP role guards | Identity owner | Same UID preserves ERP privileges; grant/revoke transport only; serialize claims writer; cached-token deny | blocked |
| M2 publisher/revision/IAM and cross-store revocation convergence | ERP + SRE | Staging outbox replay, guardian changes during trip, outage/recovery, least-privilege publisher | not run |
| M1/M2 real legacy identity/history inventory and mapping approval | Data migration owner | Signed scope/student/guardian/history mapping, counts, unknown-path review | blocked |
| M1–M5 real backup restore and multi-store cutover rollback | SRE + data owner | Restore independent backups; rehearse before/after-new-write rollback with school process | not run |
| M3 physical Android screen-off/swipe-away/OS kill/battery saver/GPS-off | Mobile QA | Every DEVICE_TEST_PLAN Android row with observed freshness/battery logs | not run |
| M3 iOS Always/denied/lock/force-quit/restart and offline queues | Mobile QA | Physical iOS matrix and documented OS limits; ten-minute reconnect | not run |
| M3 actual Maps keys, real route capture/stop edit and path replay | Mobile + maps owner | Restricted keys on signed Android/iOS/web, driven route and AM/PM order | not run |
| M3 eight-hour grant expiry and pending local buffer policy | School + mobile owner | Staged short lease, retained queue recovery, safe operational handoff | not run |
| M4 APNs/FCM multi-device/sibling/quiet-hours/locale/tap/terminated lifecycle | Mobile + SRE | Full physical M4 matrix, actual display latency and wrong-recipient checks | not run |
| M4 SOS/ambiguous send/dead-letter operational handling | School safety + SRE | Real staged emergency drill, channel acknowledgement and quarantine recovery | not run |
| M5 Storage V4 signing/expiry/CORS and real file picking | SRE + mobile QA | Production-equivalent staging IAM and physical PDF/JPEG/PNG upload/download | not run |
| M5 indexes, scheduler, report month aggregates and nightly reminders | Backend + SRE | Deployed staging indexes, actual scheduler executions, independent report reconciliation | not run |
| M5 TalkBack/VoiceOver/keyboard/long names/photos | Accessibility QA | Full parent/driver/admin journeys; automated 200%/48dp checks alone insufficient | not run |
| M5 Kannada PDF glyphs and language/permission review | Kannada reviewer + school | Visually inspect exports, UI and store text on devices | not run |
| M5 source suppression/privacy request handling and backup/export retention | Privacy officer + ERP owner | Verified request, ERP/Auth coordination, sibling safeguards, incident notes, backup restore and documented retention | blocked |
| M6 local 20-bus/600-student handler load and failure rehearsal | Backend lead | LOAD_REHEARSAL evidence; no claim of cloud capacity | done |
| M2/M4/M5/M6 real staging scale, cold starts, Pub/Sub backlog and monthly cost | SRE + finance | staging-replay + Cloud Monitoring export, 20-school concurrency and quota/read-cost checks | not run |
| M6 App Check Play Integrity/App Attest/web and rules enforcement | Mobile + SRE | Signed real-device attestation/recovery; reject missing/invalid App Check at callable, Firestore, RTDB and Storage | not run |
| M6 dependency advisories, SDK review and independent security review | Security/dependency owner | Resolve or explicitly accept remaining audit findings; independent review after managed-scan timeout | blocked |
| M6 monitoring/alert routing/budget controls and operators | SRE + finance | Install documented dashboard/policies, synthetic alerts with receipt/ack time, service-specific caps verified | not run |
| M3/M4/M6 signed AAB/IPA, Play/TestFlight and privacy manifests | Release owner | Signature verification, internal distribution, provisioning/capabilities review | not run |
| M3/M4/M6 store declarations, privacy URL/support/reviewer account | Release + privacy owner | Approve STORE_MATERIAL against actual binary/SDK behavior and institution practices | blocked |
| M6 one-school pilot owner/consent/fallback/success review | School lead + privacy officer | PILOT.md entry criteria and named sign-off, previous-process rehearsal | blocked |
| Production deployment and real sends | Release authority | Separate explicit authorization after all applicable gates close | blocked |

Historical M1 deferred maps/ETA/parent UX and M4 notification implementation are built in M3–M5. Their **physical behavior** remains not run above. No remaining gate is closed merely because a later milestone exists. When updating a row, add date, verifier, environment/artifact version and evidence location; do not change “blocked” to “done” without the missing host/owner decision.
