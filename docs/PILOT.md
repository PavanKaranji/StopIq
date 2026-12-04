# Pilot plan — future owner-approved activity

M6 does not enroll a school, send real pushes or deploy a pilot. Use one school and one bus first; add a second bus only after three consecutive successful school days. Name the school transport lead, primary/backup driver, ERP lead, SRE/on-call, privacy officer and mobile release owner in the private pilot ticket. Obtain approved guardian notices/consent/legal basis and staff training before real data enters the pilot.

## Entry and sequence

1. Close all high-severity GO_NO_GO gates applicable to a real pilot. Complete host binding, backup restore, physical background GPS/push tests, signed staging builds, App Check and monitoring. Use synthetic identities in the first staging rehearsal.
2. Record the school's previous roster/phone/paper process, contact tree, safe driver communication procedure and incident authority. Maintain it in parallel; never ask a moving driver to debug or use the phone.
3. Shadow a complete AM/PM trip without live notifications. Compare actual positions, stop arrivals, attendance, timetable and ground-truth observer timestamps. Collect driver battery and network records without exporting child/location data to public logs.
4. After school and privacy/release owner approval, enable a short tenant live-send lease for the pilot group only. Verify expected device tokens and recipients before the first real event. Start with one school/one bus; do not enable tenant-wide broadcasts as a connectivity test.
5. Run five school days before the second bus and at least ten successful days before a wider rollout decision. A separate approval is required for each expansion.

## Success criteria (targets, not measured claims)

| Measure | Acceptance target / evidence |
|---|---|
| GPS freshness during active moving trip | ≥95% of observed updates ≤15 s old; ≥99% ≤60 s; all gaps explained; no fabricated timestamps |
| Notifications | 95th-percentile observed device display ≤15 s from event; no duplicates/wrong recipients; FCM acceptance alone is insufficient |
| SOS | all responsible admins receive/acknowledge per school emergency policy; target display ≤10 s p95; phone/radio escalation runs in parallel and is never replaced by push |
| Attendance | 100% observed boarding/drop events reconcile to the actual roster; retries do not duplicate; no wrong-child history |
| Offline recovery | 10-minute outage buffers in order, survives restart, flushes once, and never makes stale points appear current |
| Battery | ≤8 percentage points/hour on the nominated test phones during a two-hour trip, measured against idle baseline; no thermal shutdown or OS-kill gaps |
| Reliability | screen-off/background and supported restart matrix passes; iOS force-quit limits are explained; no claim of guaranteed delivery after termination |
| Privacy/security | zero cross-tenant/child leaks; revoked driver cannot continue; no production PII/tokens in diagnostic logs |
| Operations | on-call sees and acknowledges failures; report counts, signed-link expiry, retention dry-run and backup restore agree |

Record OS/device/network, route duration, battery start/end, event IDs, ground-truth time and receipt/display/acknowledgement times. Keep evidence in restricted school storage; put only aggregate outcomes and IDs in the engineering ticket.

## Daily review

Before AM: last ERP sync and roster changes, driver/vehicle assignment, permissions, charged phone/mount, notification lease, token validity, support contacts and previous-process readiness. During trips: stale map/queue health, safe observer checks, delivery failures and SOS handling. After PM: reconcile attendance/distance/times; inspect duplicates/missing updates, battery loss, logs/dead letters, document reminders, privacy requests and costs; document owner/next-day action. Collect guardian/driver feedback in English/Kannada. Renew a live-send lease only after review; it expires within 24 hours.

## Kill switch and rollback

Wrong recipient, missing child/drop record, sustained stale GPS, unacknowledged SOS, rising backlog, or unapproved data collection stops expansion immediately. The transport lead decides whether to stop the pilot the same day.

1. Release operator sets server-only `tenants/T/config/release.notificationMode` to `dry_run` and `acceptNewTrips` to false. Expire liveUntil. Existing in-flight FCM chunks cannot be recalled; verify the next attempted chunk is dry-run.
2. Keep active tracking/attendance available until the bus is safe and the office completes the handoff. Use the previous phone/radio/paper roster. Tell authorized guardians through the school's existing channel; no ad-hoc bulk push is sent by this preparation work.
3. Finish the trip, preserve queued offline data and export new attendance for reconciliation. Do not erase traces or replay ambiguous notifications. Suspend ERP transport-link publication only after preserving its watermark.
4. Revert clients/configuration to the previously approved process/build under the release owner's procedure. Before restoring data, identify new pilot records so they are not overwritten. CUTOVER.md governs journal/backups and manual conflicts; shared ERP master/Auth data is never deleted.
5. Review cause with school/SRE/privacy owners. Re-entry requires a new staged drill and explicit sign-off. No automatic restart based solely on a green dashboard.
