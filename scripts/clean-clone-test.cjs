#!/usr/bin/env node
const cp = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const node22 = "/opt/homebrew/opt/node@22/bin/node";
const branch = process.env.STOPIQ_CLEAN_BRANCH ?? "stopiq-integration";
const repos = [
  { name: "StopIq", path: path.resolve(__dirname, "..") },
  { name: "VidyaNexusTheApp", path: path.resolve(__dirname, "../../VidyaNexusTheApp") },
];

function run(label, command, args, cwd, env, logDir) {
  const result = cp.spawnSync(command, args, {
    cwd,
    env,
    encoding: "utf8",
    maxBuffer: 32 * 1024 * 1024,
    timeout: 1200000,
  });
  fs.writeFileSync(
    path.join(logDir, `${label}.log`),
    `${result.stdout ?? ""}\n${result.stderr ?? ""}\n${result.error ?? ""}`,
  );
  if (result.error || result.status !== 0) {
    throw new Error(`${label} failed (exit ${result.status ?? "unknown"}); see ${path.join(logDir, `${label}.log`)}`);
  }
  return result.stdout ?? "";
}

function githubRemote(repo, remoteName) {
  const names = cp.execFileSync("git", ["-C", repo.path, "remote"], { encoding: "utf8" }).trim().split("\n");
  if (!names.includes(remoteName)) throw new Error(`${repo.name} has no ${remoteName} remote`);
  const url = cp.execFileSync("git", ["-C", repo.path, "remote", "get-url", remoteName], { encoding: "utf8" }).trim();
  if (/^[^/]+:[^/]+\//.test(url) && !url.includes("://")) {
    if (!/^git@github\.com:/.test(url)) throw new Error(`${repo.name} origin is not GitHub`);
    return url;
  }
  let parsed;
  try { parsed = new URL(url); } catch { throw new Error(`${repo.name} origin is not a valid GitHub URL`); }
  if (parsed.hostname.toLowerCase() !== "github.com") throw new Error(`${repo.name} origin is not GitHub`);
  if (parsed.username || parsed.password || parsed.search) throw new Error(`${repo.name} origin embeds credentials; refusing`);
  return url;
}

function packageLockDirs(root) {
  const result = [];
  function visit(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (!entry.isDirectory()) continue;
      if ([".git", "node_modules", ".dart_tool", "build", "dist", ".next"].includes(entry.name)) continue;
      const child = path.join(dir, entry.name);
      if (fs.existsSync(path.join(child, "package-lock.json"))) result.push(child);
      visit(child);
    }
  }
  if (fs.existsSync(path.join(root, "package-lock.json"))) result.push(root);
  visit(root);
  return [...new Set(result)];
}

function assertNoProjectNpmCredentials(root) {
  for (const dir of packageLockDirs(root)) {
    const config = path.join(dir, ".npmrc");
    if (!fs.existsSync(config)) continue;
    const contents = fs.readFileSync(config, "utf8");
    if (/^\s*(?:[^#\n]*:)?(?:_authToken|_auth|password)\s*=/im.test(contents)) {
      throw new Error(`refusing npm install because ${path.relative(root, config)} contains credential settings`);
    }
  }
}

function workingTreePaths(root) {
  return cp.execFileSync("git", ["-C", root, "status", "--porcelain=v1", "--untracked-files=all"], {
    encoding: "utf8",
  }).split("\n").filter(Boolean).map((line) => line.slice(3));
}

function main(argv) {
  if (argv.includes("--help")) {
    console.log("Usage: scripts/clean-clone-test [--branch stopiq-integration] [--stopiq-remote origin] [--vidya-remote origin]\nClones both selected GitHub remotes into a retained /tmp directory, installs npm dependencies and resolves Flutter packages, then runs StopIQ scripts/check-all. No checkout is deleted.");
    return;
  }
  if (!fs.existsSync(node22)) throw new Error("Node 22 is required; install it locally first");
  let selectedBranch = process.env.STOPIQ_CLEAN_BRANCH ?? branch;
  let stopIqRemote = process.env.STOPIQ_CLEAN_STOPIQ_REMOTE ?? "origin";
  let vidyaRemote = process.env.STOPIQ_CLEAN_VIDYA_REMOTE ?? "origin";
  for (let i = 0; i < argv.length; i++) {
    if (!argv[i + 1]) throw new Error("Invalid clean-clone-test arguments; use --help");
    if (argv[i] === "--branch") selectedBranch = argv[++i];
    else if (argv[i] === "--stopiq-remote") stopIqRemote = argv[++i];
    else if (argv[i] === "--vidya-remote") vidyaRemote = argv[++i];
    else throw new Error("Invalid clean-clone-test arguments; use --help");
  }
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "stopiq-clean-clone-"));
  const logs = path.join(root, "logs");
  fs.mkdirSync(logs);
  const npmUserConfig = path.join(root, "npm-user-empty.npmrc");
  const npmGlobalConfig = path.join(root, "npm-global-empty.npmrc");
  fs.writeFileSync(npmUserConfig, "");
  fs.writeFileSync(npmGlobalConfig, "");
  const env = {
    HOME: process.env.HOME,
    PATH: `${path.dirname(node22)}:/opt/homebrew/bin:/usr/bin:/bin`,
    JAVA_HOME: "/Applications/Android Studio.app/Contents/jbr/Contents/Home",
    CI: "true",
    NODE_ENV: "test",
    GCLOUD_PROJECT: "demo-stopiq",
    FIREBASE_CLI_DISABLE_UPDATE_CHECK: "true",
    FIREBASE_CLI_DISABLE_TELEMETRY: "true",
    GIT_TERMINAL_PROMPT: "0",
    npm_config_userconfig: npmUserConfig,
    npm_config_globalconfig: npmGlobalConfig,
    npm_config_audit: "false",
    npm_config_fund: "false",
    PUB_HOSTED_URL: "https://pub.dev",
  };

  console.log(`Retained clean-clone workspace: ${root}`);
  console.log(`Branch: ${selectedBranch}`);
  for (const repo of repos) {
    const remoteName = repo.name === "StopIq" ? stopIqRemote : vidyaRemote;
    console.log(`Cloning ${repo.name} from GitHub remote ${remoteName}...`);
    run(
      `clone-${repo.name}`,
      "git",
      ["clone", "--single-branch", "--branch", selectedBranch, githubRemote(repo, remoteName), path.join(root, repo.name)],
      root,
      env,
      logs,
    );
  }

  for (const repo of repos) {
    const clone = path.join(root, repo.name);
    assertNoProjectNpmCredentials(clone);
    for (const dir of packageLockDirs(clone)) {
      const relative = path.relative(clone, dir) || ".";
      console.log(`${repo.name}: installing npm dependencies in ${relative}`);
      run(`npm-${repo.name}-${relative.replace(/[^a-z0-9]+/gi, "-")}`, "npm", ["ci"], dir, env, logs);
    }
    const flutter = path.join(os.homedir(), "flutter/bin/flutter");
    for (const dir of [path.join(clone, "packages/stopiq_transport"), path.join(clone, "mobile")]) {
      if (!fs.existsSync(path.join(dir, "pubspec.yaml"))) continue;
      console.log(`${repo.name}: resolving Flutter packages in ${path.relative(clone, dir)}`);
      run(`pub-${repo.name}-${path.basename(dir)}`, flutter, ["--no-version-check", "pub", "get"], dir, env, logs);
    }
  }
  const clonedStopIq = path.join(root, "StopIq");
  console.log("Running the full cross-repository check-all gate...");
  run("check-all", path.join(clonedStopIq, "scripts/check-all"), [], clonedStopIq, env, logs);
  for (const repo of repos) {
    const paths = workingTreePaths(path.join(root, repo.name));
    if (paths.length) {
      console.log(`${repo.name}: tool-generated changes in retained temporary clone:`);
      for (const file of paths) console.log(`  ${JSON.stringify(file)}`);
    }
  }
  console.log(`Clean clone and check-all passed. Retained workspace: ${root}`);
}

if (require.main === module) {
  try { main(process.argv.slice(2)); }
  catch (error) { console.error(error.message); process.exitCode = 1; }
}

module.exports = { assertNoProjectNpmCredentials, githubRemote, packageLockDirs, workingTreePaths };
