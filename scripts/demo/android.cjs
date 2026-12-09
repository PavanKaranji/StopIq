const { spawnSync, spawn } = require("node:child_process");
const { root, path, config, json } = require("./common.cjs");
async function main() {
  config();
  const health = await json("http://127.0.0.1:4199/health");
  if (health.project !== "demo-stopiq" || !health.ready)
    throw Error("Run start-demo first");
  const device = process.argv[2] ?? "emulator-5554";
  const sdk =
    process.env.ANDROID_HOME ??
    path.join(require("node:os").homedir(), "Library/Android/sdk");
  const adb = path.join(sdk, "platform-tools/adb");
  for (const port of [4100, 5001, 9099, 8080, 9000, 9199]) {
    const r = spawnSync(
      adb,
      ["-s", device, "reverse", `tcp:${port}`, `tcp:${port}`],
      { stdio: "inherit" },
    );
    if (r.status !== 0) throw Error(`adb reverse failed for ${device}:${port}`);
  }
  console.log(
    `demo-stopiq via adb reverse on ${device}; no manual forwarding needed.`,
  );
  const flutter =
    process.env.STOPIQ_FLUTTER ??
    path.join(require("node:os").homedir(), "flutter/bin/flutter");
  const child = spawn(
    flutter,
    [
      "--no-version-check",
      "run",
      "--debug",
      "--no-pub",
      "-d",
      device,
      "--dart-define-from-file=config/demo.android.json",
      "--dart-define=EMULATOR_HOST=127.0.0.1",
      "--dart-define=STOPIQ_ERP_ORIGIN=http://127.0.0.1:4100",
      "--dart-define=STOPIQ_EXCHANGE_ORIGIN=http://127.0.0.1:5001/demo-stopiq/us-central1",
    ],
    {
      cwd: path.join(root, "mobile"),
      stdio: "inherit",
      env: {
        ...process.env,
        STOPIQ_LOCAL_DEMO: "true",
        "ORG_GRADLE_PROJECT_android.builder.sdkDownload": "false",
      },
    },
  );
  child.on("error", (e) => {
    console.error(e.message);
    process.exitCode = 1;
  });
  child.on("exit", (code) => {
    process.exitCode = code ?? 1;
  });
}
main().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});
