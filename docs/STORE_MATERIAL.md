# Store and privacy preparation — drafts for owner review

Audience: authorized adult drivers, school transport staff and guardians. Children are data subjects, even though this app does not offer child accounts. The school/privacy officer must approve the final audience classification and notices. Do not submit these drafts as verified declarations until the actual release binary, SDK behavior and institutional practices are reviewed.

## Suggested listing text

Short description: “School bus tracking, attendance and transport updates for authorized families and staff.”

Description: “StopIQ connects a school's transport team with authorized guardians. Drivers start assigned trips and record boarding/drop-off; guardians see their child's active bus, arrival estimates and trip updates; administrators manage routes, vehicles, incidents and reports. Background location is used on the driver's device during an active trip so the school can follow the bus when the screen is off. Access is assigned by the school. Location freshness and network availability are shown; the app does not replace the school's emergency contact procedure.”

Do not advertise guaranteed safety, always-on delivery, exact ETA or tracking after force quit. Screenshots/demo videos must use synthetic students, tokens, locations and phone numbers. Add a working support address, school/processor identity and privacy-policy URL; do not invent them here.

## Background-location declaration and rationale

Play declaration draft: “The core feature is continuous tracking of an assigned school transport trip on the authorized driver's device. During a trip, location updates provide the bus position and stop ETA to permitted guardians and staff, including when the driver locks the screen or uses another app. Android shows a persistent foreground-service notification. Capture stops after the trip is ended. Parent devices do not need background GPS for viewing a bus. Denying permission leaves a truthful limited experience and guidance to contact transport staff.”

Prominent English disclosure: “StopIQ collects your device location during an active driving trip, even when the app is closed or not in use, to show the bus location and arrival estimates to authorized school staff and guardians. Tracking stops when you end the trip.”

Kannada draft: “ಸಕ್ರಿಯ ಚಾಲನಾ ಪ್ರಯಾಣದ ವೇಳೆ, ಆ್ಯಪ್ ಮುಚ್ಚಿದ್ದರೂ ಅಥವಾ ಬಳಕೆಯಲ್ಲಿಲ್ಲದಿದ್ದರೂ StopIQ ನಿಮ್ಮ ಸಾಧನದ ಸ್ಥಳವನ್ನು ಸಂಗ್ರಹಿಸುತ್ತದೆ. ಅನುಮತಿ ಪಡೆದ ಶಾಲಾ ಸಿಬ್ಬಂದಿ ಮತ್ತು ಪೋಷಕರಿಗೆ ಬಸ್ ಸ್ಥಳ ಹಾಗೂ ಆಗಮನದ ಅಂದಾಜು ತೋರಿಸಲು ಇದನ್ನು ಬಳಸಲಾಗುತ್ತದೆ. ಪ್ರಯಾಣ ಮುಗಿಸಿದಾಗ ಸ್ಥಳ ಸಂಗ್ರಹಣೆ ನಿಲ್ಲುತ್ತದೆ.”

Notification rationale: “Allow transport notifications for trip and boarding updates. You can manage event preferences and quiet hours in Settings.” Kannada: “ಪ್ರಯಾಣ ಮತ್ತು ಹತ್ತುವಿಕೆ ಮಾಹಿತಿಗಾಗಿ ಸಾರಿಗೆ ಸೂಚನೆಗಳಿಗೆ ಅನುಮತಿ ನೀಡಿ. ಸೆಟ್ಟಿಂಗ್‌ಗಳಲ್ಲಿ ಸೂಚನೆಗಳ ಆಯ್ಕೆ ಮತ್ತು ನಿಶ್ಶಬ್ದ ಸಮಯವನ್ನು ಬದಲಾಯಿಸಬಹುದು.”

Review these against the existing in-app M3/M4 rationale strings and platform permission strings. For iOS review, demonstrate driver-only location, Always rationale, background mode, foreground fallback and end-trip stop. Provide a synthetic reviewer login and route simulator. Store approval and Kannada linguistic review remain not run. [Google background-location requirements](https://support.google.com/googleplay/android-developer/answer/9799150).

## Data-safety/privacy answer worksheet

| Data | Intended purpose / linkage | Draft answer to verify |
|---|---|---|
| Precise driver/bus location, route history | active transport operation; linked to trip/driver and indirectly children | collected, linked to identity, core functionality; background on driver only |
| Student/guardian IDs, names, class, photo, contact links | ERP assignment, access and attendance | collected/synced, linked; photos depend on ERP; no child advertising purpose |
| Boarding/drop times, incidents, reports | school accountability and support | collected, linked, retained per approved school policy |
| Device FCM token, platform/version/locale, preferences | delivery and localization | device identifiers/settings collected; provider handling must be declared |
| Phone, driver licence and vehicle documents | onboarding/contact/compliance workflow | collected for authorized staff operations; restricted access |
| Technical logs/errors | security and service reliability | IDs/counts only in app logs; review SDK diagnostics/network metadata |

Transport over Firebase uses authenticated TLS in deployed services; emulator HTTP is local-only. Do not answer “no data collected,” “anonymous,” “end-to-end encrypted,” “no third parties,” or “all data deleted immediately.” Google/Firebase/Maps and any school telephony/ERP service are processors/recipients that the owner must classify under each store's definitions. FCM acceptance is not delivery. App Check is device attestation, not proof of GPS truth. Complete the SDK inventory, including any inherited Analytics configuration, before declaring advertising/tracking answers. [Play Data safety](https://support.google.com/googleplay/android-developer/answer/10787469), [Apple privacy details](https://developer.apple.com/app-store/app-privacy-details/).

## Privacy policy outline

1. School/controller and service-provider identities, postal/support/grievance contacts and effective date.
2. Authorized adult user roles and the fact that student/child information and bus location are processed; age/guardian verification and applicable consent/legal basis must be decided by the school.
3. Exact data inventory above, ERP source, location start/stop/denial behavior, access audiences, purpose limits and processor contracts.
4. Raw GPS default 90-day policy, approved summary/notification/audit/document periods, simplified paths, backups and exports. Dry-run cleanup is not deletion.
5. Security/access controls and honest limits (GPS/network uncertainty, signed bearer links, downloaded files, privileged school access).
6. Verified access/correction/export/deletion requests, school contact and response process; coordinate source ERP/Auth, backups, incident notes and external exports. Explain pseudonymisation rather than claiming irreversible anonymisation.
7. Cross-border hosting/processing, breach/incident contact and school escalation procedure, changes to notices and consent records.
8. No advertising/profiling purpose for child transport data; verify every SDK/provider and applicable Indian child-data obligations with the institution's privacy/legal owner before publication.

This outline is not legal certification and supplies no invented retention authority or consent exemption. The host owns the final DPDP assessment, contracts and guardian process.
