const {
  fs,
  path,
  root,
  directory,
  marker,
  ports,
  save,
  tenantId,
  branches,
  json,
  until,
  sleep,
} = require("./common.cjs");
const { spawn, spawnSync } = require("node:child_process"),
  crypto = require("node:crypto"),
  net = require("node:net"),
  os = require("node:os"),
  http = require("node:http");
const children = [],
  pg = "/opt/homebrew/bin";
let pgStarted = false,
  stopping = false,
  control,
  ready = false,
  c,
  env;
function run(file, args) {
  const r = spawnSync(file, args, { cwd: root, env, encoding: "utf8" });
  if (r.status !== 0) throw Error(`${path.basename(file)} failed: ${r.stderr}`);
  console.log(`${path.basename(file)} ${args[0] ?? ""}: completed`);
  return r.stdout;
}
function child(name, file, args) {
  const fd = fs.openSync(path.join(directory, `${name}.log`), "a", 0o600);
  const p = spawn(file, args, {
    cwd: directory,
    env,
    detached: true,
    stdio: ["ignore", fd, fd],
  });
  fs.closeSync(fd);
  p.demoName = name;
  children.push(p);
  p.on("exit", (code) => {
    if (!stopping && code !== null) {
      console.error(`${name} exited (${code})`);
      void stop(1);
    }
  });
  return p;
}
async function stop(code = 0) {
  if (stopping) return;
  stopping = true;
  ready = false;
  for (const p of [...children].reverse())
    try {
      process.kill(-p.pid, "SIGTERM");
    } catch {}
  await sleep(3000);
  for (const p of children)
    try {
      process.kill(-p.pid, "SIGKILL");
    } catch {}
  if (pgStarted)
    try {
      run(`${pg}/pg_ctl`, [
        "-D",
        `${directory}/pgdata`,
        "-m",
        "fast",
        "-w",
        "stop",
      ]);
    } catch (e) {
      console.error(e.message);
    }
  control?.close();
  save("state.json", {
    pid: process.pid,
    stopped: true,
    ...(code ? { error: "Startup failed; inspect supervisor.log" } : {}),
  });
  process.exit(code);
}
async function main() {
  process.umask(0o077);
  require("./network-guard.cjs");
  const clientHost = process.argv.includes("--lan")
    ? process.argv[process.argv.indexOf("--lan") + 1]
    : "127.0.0.1";
  if (
    clientHost !== "127.0.0.1" &&
    !Object.values(os.networkInterfaces())
      .flat()
      .some(
        (a) => a?.address === clientHost && !a.internal && a.family === "IPv4",
      )
  )
    throw Error("--lan must be an IPv4 address assigned to this Mac");
  if (
    clientHost !== "127.0.0.1" &&
    !/^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)/.test(clientHost)
  )
    throw Error("LAN demo requires an RFC1918 address");
  const cache = path.join(os.homedir(), ".cache/firebase/emulators");
  for (const artifact of [
    "cloud-firestore-emulator-v1.22.0.jar",
    "firebase-database-emulator-v4.11.2.jar",
    "cloud-storage-rules-runtime-v1.1.3.jar",
    "pubsub-emulator-0.8.38",
    "ui-v1.15.0",
  ]) {
    if (!fs.existsSync(path.join(cache, artifact)))
      throw Error(
        `Missing cached emulator: ${artifact}; no download permitted`,
      );
  }
  const erp = fs.realpathSync(process.env.STOPIQ_ERP_REPO);
  for (const p of [
    path.join(
      erp,
      "server/neon-api/migrations/024_stopiq_revocation_nudge.sql",
    ),
    path.join(
      root,
      "functions/node_modules/firebase-tools/lib/bin/firebase.js",
    ),
    `${pg}/initdb`,
  ])
    if (!fs.existsSync(p)) throw Error(`Missing installed prerequisite ${p}`);
  for (const p of Object.values(ports)) {
    const s = net.createServer();
    await new Promise((resolve, reject) => {
      s.once("error", reject);
      s.listen(p, "127.0.0.1", resolve);
    });
    await new Promise((r) => s.close(r));
  }
  c = {
    marker,
    root,
    directory,
    erp,
    ports,
    project: "demo-stopiq",
    clientHost,
    bind: clientHost === "127.0.0.1" ? "127.0.0.1" : "0.0.0.0",
    controlSecret: crypto.randomBytes(32).toString("hex"),
    serviceSecret: crypto.randomBytes(32).toString("base64url"),
  };
  const keyEnv = {},
    publicKeys = [],
    scopes = branches.map((branchId) => ({ tenantId, branchId })),
    now = Math.floor(Date.now() / 1000);
  for (const purpose of ["identity", "outbox"]) {
    const pair = crypto.generateKeyPairSync("ed25519"),
      kid = `b4-${purpose}`,
      prefix = `STOPIQ_${purpose.toUpperCase()}`;
    Object.assign(keyEnv, {
      [`${prefix}_KEY_ID`]: kid,
      [`${prefix}_PRIVATE_KEY`]: pair.privateKey.export({
        type: "pkcs8",
        format: "pem",
      }),
      [`${prefix}_AUDIENCE`]: "stopiq:demo-stopiq",
      [`${prefix}_SCOPES`]: JSON.stringify(scopes),
      [`${prefix}_NOT_BEFORE`]: String(now - 60),
      [`${prefix}_NOT_AFTER`]: String(now + 86400),
    });
    publicKeys.push({
      kid,
      publicKey: pair.publicKey.export({ type: "spki", format: "pem" }),
      scopes,
      purposes: [purpose],
      notBefore: now - 60,
      notAfter: now + 86400,
    });
  }
  env = {
    PATH: process.env.PATH,
    LC_ALL: "C",
    NODE_ENV: "test",
    JAVA_HOME: "/Applications/Android Studio.app/Contents/jbr/Contents/Home",
    GCE_METADATA_HOST: "127.0.0.1:9",
    GCE_METADATA_IP: "127.0.0.1",
    CLOUDSDK_CONFIG: path.join(directory, "gcloud"),
    GCLOUD_PROJECT: "demo-stopiq",
    GOOGLE_CLOUD_PROJECT: "demo-stopiq",
    FIREBASE_AUTH_EMULATOR_HOST: "127.0.0.1:9099",
    FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080",
    FIREBASE_DATABASE_EMULATOR_HOST: "127.0.0.1:9000",
    FIREBASE_STORAGE_EMULATOR_HOST: "127.0.0.1:9199",
    PUBSUB_EMULATOR_HOST: "127.0.0.1:8085",
    FIREBASE_CLI_DISABLE_UPDATE_CHECK: "true",
    CI: "true",
    XDG_CONFIG_HOME: path.join(directory, "config"),
    FIREBASE_EMULATORS_PATH: path.join(
      os.homedir(),
      ".cache/firebase/emulators",
    ),
    NODE_OPTIONS: `--require=${path.join(__dirname, "network-guard.cjs")}`,
    STOPIQ_ENABLED: "true",
    STOPIQ_ACCESS_ENABLED: "true",
    STOPIQ_OUTBOX_DELIVERY_ENABLED: "true",
    STOPIQ_OUTBOX_URL:
      "http://127.0.0.1:5001/demo-stopiq/us-central1/stopiqReceiveErpOutbox",
    STOPIQ_ERP_MODE: "http",
    STOPIQ_ERP_HTTP_URL: "http://127.0.0.1:4100",
    STOPIQ_ERP_KEY_ID: "b4-synthetic",
    STOPIQ_ERP_SERVICE_CREDENTIAL: c.serviceSecret,
    STOPIQ_ERP_SCOPES: JSON.stringify(scopes),
    STOPIQ_ERP_PUBLIC_KEYS: JSON.stringify(publicKeys),
    NOTIFICATIONS_DRY_RUN: "true",
    JWT_ACCESS_SECRET: crypto.randomBytes(48).toString("base64url"),
    REFRESH_TOKEN_PEPPER: crypto.randomBytes(48).toString("base64url"),
    PASSWORD_RESET_TOKEN_PEPPER: crypto.randomBytes(48).toString("base64url"),
    TRUST_PROXY_HOPS: "0",
    CORS_ORIGINS: `http://${clientHost}:5173,http://localhost:5173,http://127.0.0.1:5173`,
    ...keyEnv,
  };
  c.env = env;
  save("config.json", c);
  save("state.json", { pid: process.pid, ready: false });
  control = http
    .createServer(async (req, res) => {
      res.setHeader("Content-Type", "application/json");
      if (req.url === "/health") {
        res.end(
          JSON.stringify({
            ready,
            project: "demo-stopiq",
            clientHost,
            ports,
            pid: process.pid,
            logs: directory,
            services: await require("./health.cjs").health(),
            processes: children.map((p) => ({
              name: p.demoName,
              pid: p.pid,
              running: p.exitCode === null,
            })),
          }),
        );
      } else if (
        req.url === "/stop" &&
        req.method === "POST" &&
        req.headers.authorization === `Bearer ${c.controlSecret}`
      ) {
        res.end('{"stopping":true}');
        void stop();
      } else {
        res.statusCode = 404;
        res.end("{}");
      }
    })
    .listen(ports.control, "127.0.0.1");
  process.on("SIGTERM", () => void stop());
  process.on("SIGINT", () => void stop());
  run(process.execPath, [
    path.join(root, "functions/node_modules/typescript/bin/tsc"),
    "-p",
    path.join(root, "functions"),
  ]);
  run(`${pg}/initdb`, [
    "-D",
    `${directory}/pgdata`,
    "--no-locale",
    "--encoding=UTF8",
    "--auth=trust",
    "--username=stopiq_demo",
  ]);
  run(`${pg}/pg_ctl`, [
    "-D",
    `${directory}/pgdata`,
    "-l",
    `${directory}/postgres.log`,
    "-o",
    `-h 127.0.0.1 -p ${ports.postgres} -k ${directory}`,
    "-w",
    "start",
  ]);
  pgStarted = true;
  run(`${pg}/createdb`, [
    "-h",
    "127.0.0.1",
    "-p",
    String(ports.postgres),
    "-U",
    "stopiq_demo",
    "stopiq_demo",
  ]);
  run(process.execPath, [path.join(__dirname, "seed.cjs"), "bootstrap"]);
  child("erp", process.execPath, [path.join(__dirname, "erp.cjs")]);
  await until(() => json("http://127.0.0.1:4100/healthz"), "ERP API");
  const source = path.join(directory, "functions");
  fs.mkdirSync(source);
  fs.copyFileSync(
    path.join(root, "functions/package.json"),
    path.join(source, "package.json"),
  );
  fs.symlinkSync(
    path.join(root, "functions/node_modules"),
    path.join(source, "node_modules"),
    "dir",
  );
  fs.symlinkSync(
    path.join(root, "functions/lib"),
    path.join(source, "lib"),
    "dir",
  );
  const cfg = JSON.parse(
    fs.readFileSync(path.join(root, "firebase.emulators.json"), "utf8"),
  );
  cfg.functions = { source: "functions" };
  for (const part of ["firestore", "database", "storage"])
    cfg[part].rules = path.join(root, cfg[part].rules);
  cfg.firestore.indexes = path.join(root, cfg.firestore.indexes);
  for (const [name, value] of Object.entries(cfg.emulators))
    if (typeof value === "object") {
      value.host = c.bind;
      if (ports[name]) value.port = ports[name];
    }
  save("firebase.json", cfg);
  child("firebase", process.execPath, [
    path.join(__dirname, "firebase.cjs"),
    "emulators:start",
    "--config",
    path.join(directory, "firebase.json"),
    "--project",
    "demo-stopiq",
    "--only",
    "auth,functions,firestore,database,storage,pubsub",
    "--non-interactive",
  ]);
  await until(
    async () => {
      const r = await fetch(
        "http://127.0.0.1:5001/demo-stopiq/us-central1/stopiqExchangeDriverPhone",
        {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: "{}",
        },
      );
      return r.status === 401;
    },
    "Functions emulator",
    180000,
  );
  run(process.execPath, [path.join(__dirname, "seed.cjs"), "data"]);
  child("outbox", process.execPath, [
    path.join(__dirname, "erp.cjs"),
    "worker",
  ]);
  await require("./seed.cjs").finish(c);
  child("web", process.execPath, [path.join(__dirname, "web.cjs")]);
  await until(
    async () => (await fetch("http://127.0.0.1:5173")).ok,
    "ERP admin web",
  );
  await until(
    async () => {
      const response = await fetch("http://127.0.0.1:5173/src/index.css");
      const css = await response.text();
      return response.ok && !css.includes("fonts.googleapis.com");
    },
    "offline ERP stylesheet compilation",
    30000,
  );
  ready = true;
  save("state.json", { pid: process.pid, ready: true });
  console.log("B4 READY");
}
main().catch(async (e) => {
  console.error(e.stack);
  save("state.json", { pid: process.pid, error: e.message });
  await stop(1);
});
