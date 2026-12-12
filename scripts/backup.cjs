#!/usr/bin/env node
const cp = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { isSecretLikeName, selectPushTargets } = require("./backup-core.cjs");

const repos = [
  { name: "StopIq", key: "stopiq", path: path.resolve(__dirname, "..") },
  { name: "VidyaNexusTheApp", key: "vidyanexus", path: path.resolve(__dirname, "../../VidyaNexusTheApp") },
];

function git(repo, args, options = {}) {
  const result = cp.spawnSync("git", ["-C", repo, ...args], {
    encoding: "utf8",
    maxBuffer: 128 * 1024 * 1024,
    env: { ...process.env, GIT_TERMINAL_PROMPT: "0" },
    ...options,
  });
  if (result.error || result.status !== 0) {
    throw new Error(`git ${args[0]} failed in ${repo}`);
  }
  return result.stdout ?? "";
}

function ignoredSecretNames(repo) {
  const result = cp.spawnSync(
    "git",
    ["-C", repo, "ls-files", "--others", "--ignored", "--exclude-standard", "-z"],
    { encoding: "buffer", maxBuffer: 128 * 1024 * 1024 },
  );
  if (result.error || result.status !== 0) throw new Error(`could not inspect ignored names in ${repo}`);
  return result.stdout
    .toString("utf8")
    .split("\0")
    .filter((name) => name && isSecretLikeName(name))
    .sort();
}

function repoState(repo) {
  const status = git(repo.path, ["status", "--porcelain=v1", "--untracked-files=all"]);
  const dirty = status
    .split("\n")
    .filter(Boolean)
    .map((line) => `${line.slice(0, 2)} ${line.slice(3)}`);
  const remotes = git(repo.path, ["remote"]).split("\n").filter(Boolean);
  const remoteUrls = {};
  for (const remote of remotes) {
    remoteUrls[remote] = git(repo.path, ["remote", "get-url", remote]).trim();
  }
  let vidyaBackupNonDeploying = false;
  if (repo.key === "vidyanexus") {
    const attestation = cp.spawnSync(
      "git",
      ["-C", repo.path, "config", "--bool", "--get", "remote.backup.stopiq-nondeploying"],
      { encoding: "utf8" },
    );
    vidyaBackupNonDeploying = attestation.status === 0 && attestation.stdout.trim() === "true";
  }
  return { dirty, remoteUrls, vidyaBackupNonDeploying };
}

function push(repo, remote) {
  for (const args of [["push", remote, "--all"], ["push", remote, "--tags"]]) {
    const result = cp.spawnSync("git", ["-C", repo.path, ...args], {
      encoding: "utf8",
      maxBuffer: 4 * 1024 * 1024,
      env: { ...process.env, GIT_TERMINAL_PROMPT: "0" },
    });
    if (result.error || result.status !== 0) {
      // Git output can contain credential-bearing URLs; deliberately omit it.
      throw new Error(`${repo.name}: ${args.join(" ")} to remote ${remote} failed (exit ${result.status ?? "unknown"})`);
    }
  }
  console.log(`${repo.name}: pushed all branches and tags to remote ${remote}`);
}

async function main(argv) {
  const allowVidyaOrigin = argv.includes("--allow-vidyanexus-origin");
  const unknown = argv.filter((arg) => arg !== "--allow-vidyanexus-origin");
  if (unknown.length) throw new Error("Usage: scripts/backup [--allow-vidyanexus-origin]");

  let blocked = false;
  const states = new Map();
  for (const repo of repos) {
    if (!fs.existsSync(path.join(repo.path, ".git"))) throw new Error(`${repo.name} checkout is missing`);
    console.log(`${repo.name} ignored secret-like filenames (names only):`);
    const candidates = ignoredSecretNames(repo.path);
    for (const name of candidates) console.log(`  ${JSON.stringify(name)}`);
    if (!candidates.length) console.log("  (none found)");

    const state = repoState(repo);
    states.set(repo.key, state);
    console.log(`${repo.name} uncommitted paths:`);
    if (state.dirty.length) {
      blocked = true;
      for (const line of state.dirty) console.log(`  ${line}`);
    } else {
      console.log("  (none)");
    }
  }
  if (blocked) {
    console.error("REFUSED: commit or otherwise resolve all listed paths in both repositories, then rerun. No bundles or pushes were attempted.");
    process.exitCode = 2;
    return;
  }

  const backupDir = path.join(os.homedir(), "Backups");
  fs.mkdirSync(backupDir, { recursive: true });
  const stamp = new Date().toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");
  const bundlePaths = new Map();
  for (const repo of repos) {
    const bundle = path.join(backupDir, `${repo.name}-${stamp}.bundle`);
    if (fs.existsSync(bundle)) throw new Error(`refusing to overwrite existing bundle ${path.basename(bundle)}`);
    git(repo.path, ["bundle", "create", bundle, "--all"]);
    git(repo.path, ["bundle", "verify", bundle]);
    bundlePaths.set(repo.key, bundle);
    console.log(`${repo.name}: created and verified ${bundle}`);
  }

  const pushPlan = [];
  for (const repo of repos) {
    const state = states.get(repo.key);
    try {
      const targets = selectPushTargets(repo.key, state.remoteUrls, {
        allowVidyaOrigin,
        vidyaBackupNonDeploying: state.vidyaBackupNonDeploying,
      });
      pushPlan.push({ repo, targets });
    } catch (error) {
      throw new Error(`${repo.name}: ${error.message}; verified bundle retained at ${bundlePaths.get(repo.key)}`);
    }
  }
  for (const { repo, targets } of pushPlan) {
    if (!targets.includes("backup")) console.log(`${repo.name}: no remote named backup; push skipped`);
    for (const remote of targets) push(repo, remote);
  }
  console.log(`Verified bundles are in ${backupDir}`);
}

if (require.main === module) {
  main(process.argv.slice(2)).catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
}

module.exports = { ignoredSecretNames, main, repoState };
