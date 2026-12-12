# StopIQ and VidyaNexus recovery

## Checkouts and remotes

| Repository | Local path | Remotes observed 2026-12-11 |
|---|---|---|
| StopIq | `~/dev/StopIq` | `origin` → `https://github.com/PavanKaranji/StopIq.git`; no `backup` remote configured |
| VidyaNexusTheApp | `~/dev/VidyaNexusTheApp` | `origin` → `https://github.com/PavanKaranji/VidyaNexusTheApp.git`; `backup` → `https://github.com/PavanKaranji/VidyaNexus-stopiq-backup.git` |

At this inventory, StopIq is on local `main` with uncommitted changes; VidyaNexusTheApp is on `stopiq-integration` and clean. The local StopIq checkout has only `origin/main`; VidyaNexus's `stopiq-integration` branch is available via its `backup` mirror, not its `origin` remote. The VidyaNexus local backup-only attestation is not set, so its remote will not be pushed by `scripts/backup` until the backup destination is verified and attested. Align and publish the intended branches before treating the clean-clone test as a release proof.

The `backup` remote must point to a dedicated non-deploying repository. The backup tool requires the destination URL to identify a backup repository, rejects a backup URL that aliases `origin`, and requires the local Git setting `remote.backup.stopiq-nondeploying=true` before it will push VidyaNexus to that remote. Set that attestation only after verifying the target has no deployment hooks. The script never pushes VidyaNexus to `origin` unless `scripts/backup --allow-vidyanexus-origin` is explicitly supplied; do not use that override for a deploy repository. Remotes are configurable, so confirm them before any backup push. The scripts do not print remote credentials or ignored file contents.

## Versions and prerequisites

- Node.js **22.23.5** (the scripts use `/opt/homebrew/opt/node@22/bin/node`). Node 24 may run unrelated commands but is not the supported verification runtime.
- Flutter **3.50.2** (`~/flutter`); Dart comes with Flutter.
- Android SDK Platform **36** and Build Tools **36.1.0**; Android Studio supplies the Java runtime used by the emulator/check scripts. `mobile/android` derives compile/target SDK settings from the installed Flutter SDK.
- Git, npm, a local PostgreSQL server, and the cached Firebase Emulator Suite artifacts are required by the full checks. Emulator tests use only project ID `demo-stopiq`.

## Normal backup procedure

1. Review both worktrees with `git status --short` and commit or otherwise resolve all changes. `scripts/backup` deliberately refuses to bundle or push if either checkout has any staged, unstaged, or untracked non-ignored path.
2. If VidyaNexus has a `backup` remote, verify its URL and add the local non-deploying attestation with `git -C ../VidyaNexusTheApp config remote.backup.stopiq-nondeploying true`. Run `./scripts/backup`. It first lists ignored secret-like filenames (names only), then checks both worktrees. If clean, it creates timestamped bundles for all refs under `~/Backups`, verifies each bundle, and pushes all branches and tags only to configured remotes named `backup`. A missing StopIQ `backup` remote is reported and skipped.
3. To verify a bundle without restoring over an existing checkout, use `git bundle verify ~/Backups/StopIq-<timestamp>.bundle` and `git bundle list-heads` on each bundle. Restore to a new directory with `git clone <bundle-path> <new-directory>`.
4. Store the bundles in a separately protected backup location after verifying them. A Git bundle contains committed Git objects and refs; it does not contain ignored files, uncommitted changes, dependency caches, or secrets.

If a bundle push fails, the local verified bundle remains in `~/Backups`; correct the remote configuration and rerun after confirming the destination is backup-only. No force-push or remote deletion is used.

## Clean rebuild from GitHub

Run the current verified combination with:

```sh
./scripts/clean-clone-test --vidya-remote backup
```

The script clones both selected GitHub remotes into a newly created `/tmp/stopiq-clean-clone-*` directory, installs dependencies from each lockfile and Flutter manifest, then runs the full `scripts/check-all` gate with synthetic project ID `demo-stopiq`. It retains the temporary clone and logs for review; it does not remove files. Package installation requires GitHub plus npm and pub.dev access. The gate itself uses local Postgres and Firebase emulators only; it does not deploy, use Neon, or read `.env` files. It reports tool-generated changes in the retained clone (Flutter can refresh transitive package locks under the installed SDK). The default is `origin` for both repos; VidyaNexus's `stopiq-integration` branch is not currently published on its `origin`, so use its configured GitHub `backup` mirror until branches are aligned and published. A branch must exist on both selected remotes; the script fails without falling back to a different branch.

This clean-clone check passed on 2026-12-11 with StopIq `origin/stopiq-integration` and VidyaNexus `backup/stopiq-integration`; its complete check summary is in `/tmp/stopiq-clean-clone-w2TMYm/logs/check-all.log`. The default VidyaNexus `origin` attempt correctly stopped because that branch is absent there. Keep the backup mirror read-only during this check.

For a manual rebuild on a new machine, first install Node 22, Flutter 3.50.2, Android SDK Platform 36/Build Tools 36.1.0, Git and local PostgreSQL. Then clone adjacent checkouts and install each lockfile/Flutter manifest:

```sh
mkdir -p ~/dev
git clone --branch stopiq-integration <STOPIQ_GITHUB_URL> ~/dev/StopIq
git clone --branch stopiq-integration <VIDYANEXUS_GITHUB_URL> ~/dev/VidyaNexusTheApp
cd ~/dev/StopIq/functions && npm ci
cd ~/dev/StopIq/packages/stopiq_transport && flutter pub get
cd ~/dev/StopIq/mobile && flutter pub get
cd ~/dev/VidyaNexusTheApp && npm ci
cd ~/dev/VidyaNexusTheApp/functions-fcm && npm ci
cd ~/dev/VidyaNexusTheApp/web && npm ci
cd ~/dev/StopIq && ./scripts/check-all
cd ~/dev/StopIq/mobile && flutter build apk --debug
```

Substitute a GitHub remote that actually publishes `stopiq-integration`; at present use the VidyaNexus backup mirror for that branch. For mobile tests, also run `flutter test` from `packages/stopiq_transport` and `mobile`.

## Secrets and restoration

No private key or credential value is stored in this document. Keep live credentials in the password manager and restore them only into the relevant local ignored file or the deployment secret manager; never put them in Git, bundles, or screenshots.

- StopIQ service secrets include `STOPIQ_ERP_SERVICE_CREDENTIAL`; `STOPIQ_DATABASE_URL` is sensitive if it contains credentials. The `STOPIQ_ERP_HTTP_URL`, `STOPIQ_ERP_KEY_ID`, `STOPIQ_ERP_SCOPES`, `STOPIQ_ERP_PUBLIC_KEYS`, and `STOPIQ_OUTBOX_URL` values configure service endpoints/identifiers but are not private signing material. Data Connect integration settings include `STOPIQ_ERP_SERVICE`, `STOPIQ_ERP_LOCATION`, and `STOPIQ_ERP_CONNECTOR`.
- VidyaNexus server secrets include `DATABASE_URL`, `DATABASE_URL_DIRECT`, `JWT_ACCESS_SECRET`, `PASSWORD_RESET_TOKEN_PEPPER`, `REFRESH_TOKEN_PEPPER`, and `RESEND_API_KEY`. `STOPIQ_LOCAL_DATABASE_URL` is for disposable local Postgres only. `FCM_API_KEY` may be sensitive; `FCM_VAPID_KEY`, Firebase client API keys, and App Check site keys are client configuration and must still be restricted appropriately.
- Restricted client configuration includes `MAPS_API_KEY` / `GOOGLE_MAPS_API_KEY` and Firebase web keys/App Check site keys. Keep these out of committed config where documented, restrict them to app identifiers/certificates and the required SDKs, then restore to `mobile/android/local.properties`, `mobile/ios/Flutter/MapsSecrets.xcconfig`, or the required dart-define input.
- Platform signing material includes Apple `.p8`, Android `.jks`/`.keystore`, and Firebase service-account JSON. Restore each by its expected filename from the password manager into the relevant local ignored directory or deployment secret manager and verify file permissions. Do not print or paste values into logs.

The backup scan currently flags one ignored filename in StopIq: `functions/node_modules/firebase-tools/lib/emulator/adminSdkConfig.js`. It is a Firebase CLI source module whose filename matches the broad `*adminsdk*` pattern; it is not a service-account credential. No matching ignored secret-like filename was found in VidyaNexus at the time of this check. The script reports names only and may flag similar vendor filenames in future installs.

## Monthly verification

1. Confirm the two repositories are on the same intended integration branch and inspect `git status --short`.
2. Run `./scripts/check-all` and review its recorded logs; require zero failures.
3. Run `./scripts/backup` after all work is committed. Confirm both bundle verification steps and the intended backup remote outcomes.
4. List bundle heads and restore one bundle into a new temporary directory to confirm it can be read. Do not overwrite the working checkout.
5. Review the ignored secret-like filename list and check that required credentials still exist in the password manager; the scan never checks or prints their contents.
6. Periodically run `./scripts/clean-clone-test` after the integration branch is pushed to both GitHub origins to prove a locked-dependency rebuild.
