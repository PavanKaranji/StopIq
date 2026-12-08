const {
  config,
  read,
  save,
  base,
  json,
  until,
  sleep,
} = require("./common.cjs");
const c = config();
require("./common.cjs").activate(c);
const { phoneLogin, erpLogin, call } = require("./session.cjs"),
  { login } = require("./seed.cjs");
async function main() {
  const args = process.argv.slice(2),
    a = read("accounts.json"),
    live = read("live-demo.json"),
    driver = live.driver,
    scope = { tenantId: driver.tenantId, branchId: driver.branchId },
    branch = a.branches.find((b) => b.branchId === driver.branchId);
  const session = await phoneLogin(driver),
    url = `http://127.0.0.1:9000/liveTrips/${scope.tenantId}/${live.tripId}/position.json?ns=demo-stopiq-default-rtdb&auth=${encodeURIComponent(session.idToken)}`;
  if (!(await fetch(url)).ok)
    throw Error(
      "Run demo-gps first; an active trip with a readable position is required.",
    );
  const start = performance.now();
  if (args.includes("--watch"))
    console.log(
      "Now revoke the active driver in ERP /transport-access. Waiting for cached-token denial…",
    );
  else if (args.includes("--emergency")) {
    const admin = await erpLogin(branch.adminEmail, "transport_admin", scope);
    await call(
      "transportEmergencyRevoke",
      { uid: driver.uid, reason: "safety" },
      admin.idToken,
    );
  } else {
    const admin = await login(branch.branchAdminEmail);
    await json(
      "http://127.0.0.1:4100" + base(scope) + "/access/grants",
      { subject: driver.subject, role: "driver", active: false },
      { authorization: `Bearer ${admin.accessToken}` },
    );
  }
  await until(
    async () => [401, 403].includes((await fetch(url)).status),
    "cached driver token denied",
    args.includes("--watch") ? 240000 : 30000,
  );
  const deniedAt = Date.now();
  const ms = performance.now() - start;
  let renewalDenied = false;
  try {
    await phoneLogin(driver);
  } catch (error) {
    if (![401, 403].includes(error.status)) throw error;
    renewalDenied = true;
  }
  if (!renewalDenied) throw Error("Renewal unexpectedly succeeded");
  const result = {
    node: process.version,
    mode: args.includes("--watch")
      ? "manual-web"
      : args.includes("--emergency")
        ? "emergency"
        : "erp-api",
    boundary: args.includes("--watch")
      ? "watch armed → cached token denied (includes operator time)"
      : "request initiation → cached token denied",
    latencyMs: ms,
    deniedAt,
    renewalDenied,
    uid: driver.uid,
    at: new Date().toISOString(),
  };
  save(`revocation-${result.mode}-evidence.json`, result);
  save("revocation-evidence.json", result);
  console.log(JSON.stringify(result, null, 2));
  console.log(
    "App reads/uploads must now fail. Device-local GPS buffering is retained. Reset-demo restores the fixture; an emergency block is intentionally persistent.",
  );
}
main()
  .then(() => process.exit())
  .catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
