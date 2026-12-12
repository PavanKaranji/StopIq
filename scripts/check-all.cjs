// Offline/local-only cross-repository gate. No .env files are read.
const fs = require("node:fs"),
  path = require("node:path"),
  net = require("node:net");
const { spawnSync } = require("node:child_process");
const root = path.resolve(__dirname, ".."),
  erp = path.resolve(root, "../VidyaNexusTheApp");
const flutter =
  process.env.STOPIQ_FLUTTER ??
  path.join(process.env.HOME, "flutter/bin/flutter");
const java = "/Applications/Android Studio.app/Contents/jbr/Contents/Home";
const logs = fs.mkdtempSync("/tmp/stopiq-b5-checks-");
const analyzerCeilingsPath = path.join(
  root,
  "scripts/analyzer-info-ceilings.json",
);
const analyzerInfoCeilings = JSON.parse(
  fs.readFileSync(analyzerCeilingsPath, "utf8"),
);
if (!process.version.startsWith("v22.")) throw Error("Node 22 required");
const env = {
  HOME: process.env.HOME,
  PATH: `${path.dirname(process.execPath)}:/opt/homebrew/bin:/usr/bin:/bin`,
  JAVA_HOME: java,
  CI: "true",
  NODE_ENV: "test",
  FIREBASE_CLI_DISABLE_UPDATE_CHECK: "true",
  FIREBASE_CLI_DISABLE_TELEMETRY: "true",
  GCLOUD_PROJECT: "demo-stopiq",
  STOPIQ_TEST_LOG_DIR: path.join(logs, "erp-existing"),
};
const guard = path.join(erp, "scripts/stopiq/local-only.cjs");
let failures = 0;
function run(label, cwd, bin, args, extra = {}) {
  const result = spawnSync(bin, args, {
    cwd,
    env: { ...env, ...extra },
    encoding: "utf8",
    timeout: 1200000,
    maxBuffer: 32 * 1024 * 1024,
  });
  fs.writeFileSync(
    path.join(logs, label + ".log"),
    `${result.stdout ?? ""}
${result.stderr ?? ""}
${result.error ?? ""}`,
  );
  console.log(
    `${label}: ${result.status === 0 ? "PASS" : "FAIL"} (Node ${process.version})`,
  );
  if (result.status !== 0) failures++;
  return result.status === 0;
}
function runAnalyze(label, key, cwd) {
  const result = spawnSync(
    flutter,
    [
      "--no-version-check",
      "analyze",
      "--no-pub",
      "--fatal-warnings",
      "--no-fatal-infos",
    ],
    {
      cwd,
      env,
      encoding: "utf8",
      timeout: 1200000,
      maxBuffer: 32 * 1024 * 1024,
    },
  );
  const output = `${result.stdout ?? ""}\n${result.stderr ?? ""}\n${result.error ?? ""}`;
  fs.writeFileSync(path.join(logs, label + ".log"), output);
  const infos = (output.match(/^\s*info\s+•/gm) ?? []).length;
  const ceiling = analyzerInfoCeilings[key];
  const passed = result.status === 0 && Number.isInteger(ceiling) && infos <= ceiling;
  if (passed && infos < ceiling) {
    analyzerInfoCeilings[key] = infos;
    fs.writeFileSync(
      analyzerCeilingsPath,
      JSON.stringify(analyzerInfoCeilings, null, 2) + "\n",
    );
    console.log(`${label}: lowered info ceiling ${ceiling} -> ${infos}`);
  }
  console.log(
    `${label}: ${passed ? "PASS" : "FAIL"} (Node ${process.version}; ${infos} infos / ceiling ${ceiling})`,
  );
  if (!passed) failures++;
  return passed;
}
async function main() {
  for (const repo of [root, erp]) {
    const b = spawnSync("/usr/bin/git", ["branch", "--show-current"], {
      cwd: repo,
      encoding: "utf8",
    });
    if (b.stdout.trim() !== "stopiq-integration")
      throw Error("Both repositories must use stopiq-integration");
  }
  for (const port of [9099, 8080, 9000, 9199, 4400]) {
    const used = await new Promise((resolve) => {
      const socket = net.connect(port, "127.0.0.1");
      socket.on("connect", () => {
        socket.destroy();
        resolve(true);
      });
      socket.on("error", () => resolve(false));
    });
    if (used)
      throw Error(
        `Port ${port} occupied; stop owned demo before checks. No services stopped automatically.`,
      );
  }
  for (const jar of [
    "cloud-firestore-emulator-v1.22.0.jar",
    "firebase-database-emulator-v4.11.2.jar",
    "cloud-storage-rules-runtime-v1.1.3.jar",
  ])
    if (!fs.existsSync(path.join(env.HOME, ".cache/firebase/emulators", jar)))
      throw Error(
        "Required cached emulator missing; downloads forbidden: " + jar,
      );
  for (const [name, dir] of [
    ["shared", "packages/stopiq_transport"],
    ["mobile", "mobile"],
  ]) {
    runAnalyze(name + "-analyze", name, path.join(root, dir));
    run(name + "-test", path.join(root, dir), flutter, [
      "--no-version-check",
      "test",
      "--no-pub",
    ]);
  }
  run(
    "shared-demo-test",
    path.join(root, "packages/stopiq_transport"),
    flutter,
    [
      "--no-version-check",
      "test",
      "--no-pub",
      "--dart-define=STOPIQ_LOCAL_DEMO=true",
    ],
  );
  const fn = path.join(root, "functions");
  if (
    !run("functions-build", fn, process.execPath, [
      "node_modules/typescript/bin/tsc",
    ])
  )
    throw Error("Build failed; do not test stale compiled code");
  run("functions-lint", fn, process.execPath, [
    "node_modules/eslint/bin/eslint.js",
    "src",
  ]);
  run("contract-structure", fn, process.execPath, [
    "scripts/check-erp-contract.cjs",
  ]);
  const local = { NODE_OPTIONS: `--require=${guard}` };
  run(
    "erp-existing-both-flags",
    erp,
    process.execPath,
    ["scripts/stopiq/verify-existing.cjs"],
    local,
  );
  const tests = fs
    .readdirSync(path.join(erp, "scripts/stopiq"))
    .filter(
      (n) =>
        n.endsWith(".test.cjs") &&
        !["local-postgres.test.cjs", "b3-postgres.test.cjs"].includes(n),
    )
    .map((n) => "scripts/stopiq/" + n);
  run(
    "erp-integration-and-cross-contract",
    erp,
    process.execPath,
    ["--test", "--test-concurrency=1", ...tests],
    local,
  );
  run(
    "postgres-rehearsal",
    erp,
    process.execPath,
    ["scripts/stopiq/rehearse-b3.cjs"],
    local,
  );
  run(
    "firebase-emulator-suite",
    fn,
    process.execPath,
    [
      "node_modules/firebase-tools/lib/bin/firebase.js",
      "emulators:exec",
      "--config",
      "../firebase.emulators.json",
      "--project",
      "demo-stopiq",
      "--only",
      "auth,firestore,database,storage",
      "--non-interactive",
      "npm test",
    ],
    local,
  );
  console.log(`Failures: ${failures}. Logs: ${logs}`);
  if (failures) process.exitCode = 1;
}
main().catch((e) => {
  console.error(e.message);
  console.error("Logs: " + logs);
  process.exitCode = 1;
});
