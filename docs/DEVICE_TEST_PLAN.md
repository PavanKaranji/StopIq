# M3 physical-device release gate

Status: **NOT RUN — no physical Android/iOS journey was performed in this environment.** Native compilation and emulator tests are recorded separately in M3_REPORT.md. Do not interpret them as a pass for background reliability.

Use a passenger/tester, never interact while driving. Use synthetic students on a staging tenant. Record device model, OS/build, app version, permission selections, battery %, start/end timestamps and observed server sequence/capture timestamps. Compare device capture time against RTDB `capturedAt`, not `ts` (receive time). Check the parent's selected-child status and stale indicator on a second device.

| Test | Procedure | Expected evidence | Result |
|---|---|---|---|
| Fresh Android permission flow | Start without permissions; consent, fine/precise, separate background Settings, notification prompt | No trip/GPS before foreground permission; persistent location notification during trip | Not run |
| Background declined | Decline all-the-time; allow while-in-use | Visible warning and foreground fallback; attendance usable; no fake position | Not run |
| Screen off | Drive at least 15 minutes with screen locked | Ordered samples, roughly 3–5 s moving / 15–30 s stationary when OS supplies fixes; no >60 s unexplained gaps | Not run |
| Swipe app away | Remove recent task during active trip, then reopen | Foreground notification/service survives where permitted; same trip ID resumes; no duplicate start/attendance | Not run |
| OS process death | Kill process with test tools while trip active, without clearing data | Best-effort watchdog recovery; otherwise reopening resumes same trip and persisted queue | Not run |
| Force-stop/reboot | Explicit Settings force-stop; then reboot separately | Do not expect autonomous restart; reopen + resume, no false fresh parent position | Not run |
| Airplane mode | Drive offline 2–5 minutes; request End while offline; reconnect | Queue persists, strictly ordered flush, no rewind, no premature end; one history summary after acknowledgement | Not run |
| Crash during upload | Kill between server write and local acknowledgement, reopen | Replay same point IDs, no double distance; pending end intent survives | Not run |
| Battery saver / <20% | Enable battery saver and restrict battery use; test OEM unrestricted setting | Warning/guidance; 5 s moving / 30 s stopped target, measured battery/drain and actual gaps documented | Not run |
| GPS off/on | Disable Location Services during trip; restore | Warning, no fabricated heartbeat, stream recovers; parent stale after 60 s | Not run |
| Permission revoked | Revoke location from Settings midtrip; restore foreground then Always | Warning; upload already captured data remains possible; live capture resumes only when allowed | Not run |
| Approximate location | Grant approximate only, then precise | Inaccurate samples are rejected; record whether OS produces usable fixes; guidance says enable precise | Not run |
| Stop & attendance | AM and PM; overrides, absent/boarded/dropped; repeated complete/skip | Correct trip roster, immutable events, ordered next stop, duplicate commands harmless | Not run |
| End and new trip | End online/offline; double tap; restart between acknowledgement and UI update | One completed trip, stable summary, stopped GPS, next trip uses new identity and no old coordinates | Not run |
| Eight-hour expiry | Test with short grant in controlled staging | Server rejects expired upload; UI retains queue and reports failure; operator resolves without loosening rules | Not run |
| Recorder/admin editor | Record actual road turns, dwell 45 s, long-press/drag/reorder, preview and approve | Real path retained after simplification; ordered stops match map and stored route; active route edits denied | Not run |
| Parent multi-child | Switch between children on different buses and across a trip end | Correct bus/ETA/attendance per child; no stale marker inherited from previous selection; last-update/stale accurate | Not run |
| iOS When In Use → Always | Install fresh, decline then grant Always; lock screen, switch apps | Rationale + location indicator, live updates while allowed; truthful foreground fallback | Not run |
| iOS force-quit | Force-quit active trip then reopen | No promise of delivery while terminated; stale shown; same trip/queue resumes | Not run |
| Map keys/styles | Restricted keys on signed devices, day/night, drag/follow/recenter | Tiles render, numbered stops/polyline align, bus animates and rotates; no paid routing calls | Not run |

Capture failures and OS logs without exporting real children's/location data into shared logs. A gap is a failed observation to investigate, not something to hide with a fresh timestamp. Release requires explicit owner sign-off on this matrix, store declarations and staging ERP integration; this file does not grant deployment approval.


## M4 physical notification matrix — NOT RUN

No physical push token, APNs credential or authorized live FCM project was used during implementation. All items below remain not run:

| Scenario | Expected result |
|---|---|
| Android 13+ / iOS new install, allow/deny permission | Rationale precedes system prompt; denial leaves app/inbox usable; settings can request again |
| Login and token rotation on parent, driver, admin | Own UID/device metadata updated; old token replaced; two parent devices both receive |
| Foreground / background / terminated | One alert per event, correct category/icon/color and trip grouping; no duplicate APNs/local alert |
| Android Doze, battery saver, screen off, process swipe-away | High-priority event becomes visible; record latency; explicit force-stop requires reopening |
| iOS Focus and Time Sensitive toggled on/off | SOS/approaching use time-sensitive level subject to user choice; no critical-alert claim |
| Tap on current/ended trip or SOS | Correct child and exact trip opened; ended trip never silently displays a newer trip; admin opens SOS detail |
| Two/three siblings same stop and different stops | Group names once per event; distinct stop events remain separate |
| Quiet hours across midnight, child mute, English/Kannada | Server filters/localizes correctly; safety admin alerts bypass app quiet hours |
| Logout online/offline, account switching | Online unregister clears token; offline logout reports retry requirement; no cross-account foreground alert |
| Invalid token / transient send / ambiguous crash | Invalid device pruned; only known failures retry; ambiguous send dead-lettered |
| Admin branch/route/all broadcast | Preview/confirmation, role boundaries and one-per-minute rate limit; counters reflect acceptance/failure |
| Inbox read/badge | User-only entries, persistent read state; iOS badge cleared on open/resume |
| SOS latency/operations | Authorized admins receive high-priority alert; emergency response procedure exercised |

Use the single-token tool in [NOTIFICATIONS.md](NOTIFICATIONS.md), then verify an actual end-to-end staging trip with two physical devices. Emulator dry-run proves server wiring and authorization, not APNs/FCM network delivery or OS presentation.

## M5 manual verification — pending physical devices and configured staging

Automated tests check 200% text scaling on the new Kannada admin menu, parent history/contact and driver action, plus full parent/driver home screens at 390dp; 48dp actions and representative 4.5:1 text/button contrast are covered. Still run the full parent/driver journey with TalkBack/VoiceOver, 100/150/200% system text, Kannada/English, narrow screens, keyboard focus, landscape, high contrast and reduced motion. Verify empty/error/loading states, student photos, long names and multi-child history switching.

- Upload/open PDF, JPEG and PNG vehicle documents on Android, iOS and web; reject oversized/wrong-type uploads and other-branch reads. Verify signed link expiry and regenerated downloads.
- Onboard a real staff/phone driver, sign in using OTP, assign route/vehicle, then deactivate while tracking. Confirm the old app/token cannot read/write RTDB, attendance, Firestore or notifications; confirm active trip history finalizes and all devices lose registrations. Verify reactivation requires admin action.
- Create/clone AM/PM routes, move/reorder stops on an actual keyed map, validate times/capacity, preview a bulk move and retry an interrupted ERP write with the same command ID.
- Observe a fleet page with more than 50 active trips, stale/late/SOS colors and text, pagination, trip detail, long-path replay and notification timeline. Validate deployed composite indexes and production latency/read costs.
- Generate each report over a month, check Kannada glyphs visually in a PDF reader, open CSV safely, test cross-branch denial and 15-minute production signed URLs. Confirm nightly aggregate/reminder execution across the configured local date boundary.
- Acknowledge/resolve SOS with notes and verify audit identity/time and retry deduplication. Test 30/7-day reminders with actual admin devices in a staging dry-run/push matrix.
- Rehearse retention dry-run, compaction, interrupted retries and source suppression after an approved privacy request. Review incident notes, backups and previously downloaded reports separately.

Native/web compilation does not verify Maps keys, mobile file pickers, screen readers, physical GPS, APNs/FCM delivery or IAM. Prior M3/M4 device checklists remain release gates after the FlutterFire alignment.
