const fs = require("node:fs"),
  path = require("node:path"),
  os = require("node:os");
const root = path.resolve(__dirname, "../..");
const directory = path.join("/tmp", `stopiq-b4-${process.getuid()}`);
const marker = "stopiq-b4-synthetic-v1";
const ports = {
  postgres: 55432,
  erp: 4100,
  web: 5173,
  control: 4199,
  auth: 9099,
  functions: 5001,
  firestore: 8080,
  database: 9000,
  storage: 9199,
  pubsub: 8085,
  ui: 4000,
  hub: 4400,
  logging: 4500,
};
const uid = (n) => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;
const tenantId = uid(1),
  branches = [uid(2), uid(3)],
  password = "Demo-local-only-123!";
function save(name, value) {
  fs.writeFileSync(
    path.join(directory, name),
    JSON.stringify(value, null, 2) + "\n",
    { mode: 0o600 },
  );
}
function read(name) {
  return JSON.parse(fs.readFileSync(path.join(directory, name), "utf8"));
}
function config() {
  const c = read("config.json");
  if (
    c.marker !== marker ||
    c.root !== root ||
    c.directory !== directory ||
    c.project !== "demo-stopiq"
  )
    throw Error("Not this synthetic demo");
  return c;
}
function activate(c) {
  for (const key of Object.keys(process.env)) delete process.env[key];
  Object.assign(process.env, c.env);
  require("./network-guard.cjs");
}
function credentials(c) {
  return {
    authorization: `Bearer ${c.serviceSecret}`,
    "x-stopiq-key-id": "b4-synthetic",
  };
}
function base(scope) {
  return `/api/integrations/stopiq/v1/tenants/${scope.tenantId}/branches/${scope.branchId}`;
}
async function json(
  url,
  body,
  headers = {},
  method = body === undefined ? "GET" : "POST",
) {
  const r = await fetch(url, {
    method,
    redirect: "error",
    headers: { "content-type": "application/json", ...headers },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    signal: AbortSignal.timeout(60000),
  });
  const result = await r.json();
  if (!r.ok)
    throw Object.assign(
      Error(
        `${method} ${new URL(url).pathname}: ${r.status} ${JSON.stringify(result)}`,
      ),
      { status: r.status, response: result },
    );
  return result;
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function until(fn, label, ms = 180000) {
  const end = Date.now() + ms;
  let last;
  while (Date.now() < end) {
    try {
      const v = await fn();
      if (v) return v;
    } catch (e) {
      if (e.fatal) throw e;
      last = e.message;
    }
    await sleep(300);
  }
  throw Error(`Timeout: ${label}${last ? ` (${last})` : ""}`);
}
module.exports = {
  fs,
  path,
  root,
  directory,
  marker,
  ports,
  uid,
  tenantId,
  branches,
  password,
  save,
  read,
  config,
  activate,
  credentials,
  base,
  json,
  sleep,
  until,
};
