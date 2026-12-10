# B5 native evidence — 9–10 December 2026

Android 16 emulator `emulator-5554`; installed Flutter 3.50.2; Node 22.23.5 for all Node checks. Command: `./scripts/run-demo-android emulator-5554`. Automatic adb reverse configured ERP 4100, Functions 5001, Auth 9099, Firestore 8080, RTDB 9000, Storage 9199. Local synthetic Postgres and `demo-stopiq` only. No real SMS, cloud credential or live push.

| Files | What is actually shown |
|---|---|
| `01-sign-in.png` | Branded Email/Phone form with only credentials and collapsed Demo accounts |
| `02-wrong-password.png` | One incorrect-email/password message; no revoked banner |
| `03-parent-home.png`, `04-parent-profile.png` | Parent 1's assigned child and ERP-derived North identity |
| `05-admin-home.png`, `06-admin-profile.png` | Transport admin 1's operations home and ERP identity |
| `07-driver-home.png` | Driver 1's DEMO-1 / Route 1 |
| `08-driver-profile-before-stub-removal.png` | Intermediate evidence: correct identity plus an older hardcoded card. That card was subsequently removed; do not treat this as the final Profile layout. |
| `09-multi-scope-chooser.png` | Driver 2's North and South registrations by names, without IDs |
| `10-multi-scope-north.png` | North selection opens DEMO-2 |
| `11-profile-switcher-remembered.png` | Profile reopens chooser; North is marked last selected |
| `12-multi-scope-south.png`, `13-south-profile.png` | South cover-driver identity; no bus/route assigned, correctly reflecting seed data; final Profile has no fake operator card |
| `14-logout-after-scope-switch.png` | Returned to credential form after South logout; this hot-reload process still logged an older retained callback error |
| `15-cold-driver-login.png`, `16-cold-driver-logout.png` | Final APK cold launch: Driver 1 signs in, then logs out to the clean form |

`native-startup.log` and `native-session.log` capture the initial app process (11364). `native-after-transition-fix.log` retains the subsequent hot-reload process evidence, including one `Sign in first` retained-provider error: changing a top-level provider initializer required a cold launch for the new factory. The final compiled app was rebuilt and launched as process **14763**. `native-final-cold-run.log` captures that process's startup, real emulator phone login and logout: **0** `Unhandled Exception`, **0** `EXCEPTION CAUGHT`, **0** `Bad state: Sign in first`, **0** duplicate-app `already exists`, **0** `core/no-app` matches. Do not combine the earlier and final process logs to claim the earlier failure never occurred.

Expected environment/permission warnings remain: App Check placeholder in emulator mode, disabled Firebase Analytics, Google Play service diagnostics and permission-denied listeners as auth is removed. The screenshot does not prove a physical GPS drive, live push delivery or production behavior. The South cover grant intentionally has no vehicle; no trip was started in B5 native verification.

`verification.json`, `check-all.txt`, `android-build.txt` and `all-accounts.json` record the automated results. The 16-account check exercises actual local ERP login/discovery/assertion plus Firebase exchanges; it is separate from native UI evidence. Full cross-repo logs are `/tmp/stopiq-b5-checks-HRU1Tw`; subsequent Flutter-only fixes passed shared 49/mobile 17 tests and an offline debug APK build.
