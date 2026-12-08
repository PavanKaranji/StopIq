const { config, ports, path } = require("./common.cjs");
const c = config();
const { createRequire } = require("node:module");
const erp = createRequire(path.join(c.erp, "package.json"));
const { Pool } = erp("pg");
const pool = new Pool({
  host: "127.0.0.1",
  port: ports.postgres,
  user: "stopiq_demo",
  database: "stopiq_demo",
  ssl: false,
  max: 12,
});
const withClient = async (fn) => {
  const client = await pool.connect();
  try {
    return await fn(client);
  } finally {
    client.release();
  }
};
// Local dependency injection avoids touching the production TLS/database adapter or DATABASE_URL.
const db = path.join(c.erp, "server/neon-api/src/db.js");
require.cache[db] = {
  id: db,
  filename: db,
  loaded: true,
  exports: { withClient, getPool: () => pool },
};
if (process.argv[2] === "worker") {
  const { startStopiqWorker, deliverBatch } = require(
    path.join(c.erp, "server/neon-api/src/stopiq/worker"),
  );
  const { PgStopiqStore } = require(
    path.join(c.erp, "server/neon-api/src/stopiq/store"),
  );
  const { signerFromEnvironment } = require(
    path.join(c.erp, "server/neon-api/src/stopiq/core"),
  );
  const store = new PgStopiqStore(withClient),
    sign = signerFromEnvironment(process.env);
  let stop = () => {},
    stopping = false;
  const heartbeat = setInterval(
    () => console.log(JSON.stringify({ worker: "alive", at: Date.now() })),
    10000,
  );
  process.on("SIGTERM", () => {
    stopping = true;
    clearInterval(heartbeat);
    stop();
    pool.end().then(() => process.exit());
  });
  (async () => {
    // Drain the bulk seed serially using the real claim/sign/send/settle worker, then
    // enable the usual concurrent post-commit nudge. Avoid artificial startup lease collisions.
    while (!stopping) {
      const rows = (
        await pool.query(
          "SELECT status,count(*)::int AS count FROM stopiq_outbox WHERE status<>'delivered' GROUP BY status",
        )
      ).rows;
      if (rows.some((r) => r.status === "dead"))
        throw Error("Seed outbox has a dead-letter; inspect local logs");
      if (!rows.length) break;
      await deliverBatch({ store, sign, url: process.env.STOPIQ_OUTBOX_URL });
      await require("./common.cjs").sleep(500);
    }
    if (!stopping) {
      stop = startStopiqWorker();
      console.log("Seed outbox drained; post-commit listener enabled");
    }
  })().catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
} else {
  const server = require(path.join(c.erp, "server/neon-api/src/app"))
    .createApp()
    .listen(ports.erp, c.bind, () => console.log(`ERP listening ${ports.erp}`));
  process.on("SIGTERM", () =>
    server.close(() => pool.end().then(() => process.exit())),
  );
}
