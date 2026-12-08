const {
  fs,
  path,
  root,
  directory,
  marker,
  ports,
  read,
  config,
  save,
  json,
  until,
} = require("./common.cjs");
const { spawn } = require("node:child_process");
async function main() {
  if (!process.version.startsWith("v22."))
    throw Error("Use installed Node 22. No tools will be downloaded.");
  const action = process.argv.includes("--status") ? "status" : process.argv[2],
    lan = process.argv[process.argv.indexOf("--lan") + 1];
  if (!["start", "stop", "reset", "status"].includes(action))
    throw Error("Use start, stop, reset or status");
  if (action === "stop" || action === "reset") {
    if (fs.existsSync(path.join(directory, "config.json"))) {
      const c = config();
      try {
        await json(
          `http://127.0.0.1:${ports.control}/stop`,
          {},
          { authorization: `Bearer ${c.controlSecret}` },
        );
        await until(
          () => {
            try {
              process.kill(read("state.json").pid, 0);
              return false;
            } catch {
              return true;
            }
          },
          "owned demo shutdown",
          60000,
        );
      } catch (e) {
        if (e.cause?.code !== "ECONNREFUSED") throw e;
        const state = read("state.json");
        try {
          process.kill(state.pid, 0);
          throw Error("Owner still running; inspect supervisor.log");
        } catch (x) {
          if (x.code !== "ESRCH") throw x;
        }
      }
    }
    if (action === "stop") {
      console.log(
        "Demo stopped. Synthetic files retained; reset-demo recreates them.",
      );
      return;
    }
    if (fs.existsSync(directory)) {
      config();
      fs.rmSync(directory, { recursive: true });
    }
  }
  if (action === "status") {
    config();
    console.log(
      JSON.stringify(
        await json(`http://127.0.0.1:${ports.control}/health`),
        null,
        2,
      ),
    );
    return;
  }
  if (fs.existsSync(path.join(directory, "config.json"))) {
    config();
    try {
      const h = await json(`http://127.0.0.1:${ports.control}/health`);
      console.log(JSON.stringify(h, null, 2));
      if (!h.ready)
        throw Error("Demo is still starting; inspect supervisor.log");
      return;
    } catch (e) {
      if (e.cause?.code !== "ECONNREFUSED") throw e;
      const state = read("state.json");
      try {
        process.kill(state.pid, 0);
        throw Error("Recorded owner is still running; inspect supervisor.log");
      } catch (error) {
        if (error.code !== "ESRCH") throw error;
      }
      fs.rmSync(directory, { recursive: true });
      console.log("Starting fresh synthetic data after the previous stop.");
    }
  }
  fs.mkdirSync(directory, { mode: 0o700, recursive: true });
  const log = fs.openSync(path.join(directory, "supervisor.log"), "a", 0o600);
  const args = [path.join(__dirname, "supervisor.cjs")];
  if (process.argv.includes("--lan")) args.push("--lan", lan);
  const child = spawn(process.execPath, args, {
    cwd: root,
    detached: true,
    stdio: ["ignore", log, log],
    env: {
      PATH: `${path.dirname(process.execPath)}:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin`,
      STOPIQ_ERP_REPO:
        process.env.STOPIQ_ERP_REPO ??
        path.resolve(root, "../VidyaNexusTheApp"),
    },
  });
  child.unref();
  fs.closeSync(log);
  console.log(`Starting local demo. Log: ${directory}/supervisor.log`);
  const health = await until(
    async () => {
      if (fs.existsSync(path.join(directory, "state.json"))) {
        const s = read("state.json");
        if (s.error) throw Object.assign(Error(s.error), { fatal: true });
      }
      return (await json(`http://127.0.0.1:${ports.control}/health`)).ready
        ? await json(`http://127.0.0.1:${ports.control}/health`)
        : false;
    },
    "demo ready (inspect supervisor.log)",
    900000,
  );
  console.log(JSON.stringify(health, null, 2));
  console.log(
    "What to see: branch admin → 3 registered drivers across two branches; transport admin → routes/fleet/history/log; parent → assigned children + live ETA + inbox; driver → assigned roster + trip.",
  );
  console.log(
    `Accounts/IDs: ${directory}/accounts.json\nERP admin: http://${health.clientHost}:${ports.web}/transport-access\nNext: ./scripts/demo-gps\nSee docs/DEMO.md. No SMS or push is sent.`,
  );
}
main().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});
