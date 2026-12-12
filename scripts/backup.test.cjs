const test = require("node:test");
const assert = require("node:assert/strict");
const cp = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { isSecretLikeName, selectPushTargets } = require("./backup-core.cjs");

test("ignored secret-name filter matches requested filename patterns only", () => {
  for (const name of [
    ".env",
    ".env.local",
    "ios/AuthKey_TEST.p8",
    "certs/signing.pem",
    "android/release.jks",
    "android/upload.keystore",
    "keys/serviceAccount-prod.json",
    "functions/adminSdkConfig.js",
  ]) assert.equal(isSecretLikeName(name), true, name);
  assert.equal(isSecretLikeName("docs/README.md"), false);
});

test("VidyaNexus pushes only to designated backup by default", () => {
  assert.deepEqual(
    selectPushTargets("vidyanexus", {
      origin: "https://github.com/example/VidyaNexusTheApp.git",
      backup: "https://github.com/example/VidyaNexus-backup.git",
    }, { vidyaBackupNonDeploying: true }),
    ["backup"],
  );
});

test("VidyaNexus origin requires the explicit override", () => {
  assert.deepEqual(
    selectPushTargets(
      "vidyanexus",
      {
        origin: "https://github.com/example/VidyaNexusTheApp.git",
        backup: "https://github.com/example/VidyaNexus-backup.git",
      },
      { allowVidyaOrigin: true, vidyaBackupNonDeploying: true },
    ),
    ["backup", "origin"],
  );
});

test("backup push refuses origin aliases and remotes not named as backup repositories", () => {
  assert.throws(
    () =>
      selectPushTargets("vidyanexus", {
        origin: "https://github.com/example/VidyaNexusTheApp.git",
        backup: "https://github.com/example/VidyaNexusTheApp.git",
      }, { vidyaBackupNonDeploying: true }),
    /aliases origin/,
  );
  assert.throws(
    () =>
      selectPushTargets("vidyanexus", {
        backup: "https://github.com/example/VidyaNexusTheApp.git",
      }, { vidyaBackupNonDeploying: true }),
    /dedicated backup repository/,
  );
});

test("VidyaNexus backup push requires a local non-deploying remote attestation", () => {
  assert.throws(
    () => selectPushTargets("vidyanexus", {
      backup: "https://github.com/example/VidyaNexus-backup.git",
    }),
    /stopiq-nondeploying=true/,
  );
});

test("git bundle create --all and verify work for a clean repository", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "stopiq-bundle-test-"));
  const repo = path.join(root, "repo");
  fs.mkdirSync(repo);
  const git = (args) => {
    const result = cp.spawnSync("git", ["-C", repo, ...args], { encoding: "utf8" });
    assert.equal(result.status, 0, result.stderr);
  };
  git(["init", "--quiet", "--initial-branch=main"]);
  git(["config", "user.name", "Backup Test"]);
  git(["config", "user.email", "backup-test@localhost"]);
  fs.writeFileSync(path.join(repo, "README.md"), "synthetic bundle fixture\n");
  git(["add", "README.md"]);
  git(["commit", "--quiet", "-m", "fixture"]);
  const bundle = path.join(root, "fixture.bundle");
  git(["bundle", "create", bundle, "--all"]);
  git(["bundle", "verify", bundle]);
  assert.equal(fs.existsSync(bundle), true);
});
