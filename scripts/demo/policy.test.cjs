const test = require("node:test"),
  assert = require("node:assert/strict"),
  path = require("node:path");
const { spawnSync } = require("node:child_process");
const guard = path.join(__dirname, "network-guard.cjs");
const run = (source) =>
  spawnSync(process.execPath, ["--require", guard, "-e", source], {
    env: { PATH: process.env.PATH },
    encoding: "utf8",
  });
test("demo guard rejects remote TCP before connection, including public IP literals", () => {
  for (const host of ["example.invalid", "8.8.8.8", "169.254.169.254"]) {
    const r = run(
      `require('node:net').connect({host:${JSON.stringify(host)},port:443})`,
    );
    assert.notEqual(r.status, 0);
    assert.match(r.stderr, /blocked non-loopback/);
  }
});
test("demo guard refuses environment and application-default credential reads", () => {
  for (const file of [
    "/tmp/.env",
    "/tmp/.env.local",
    "/tmp/application_default_credentials.json",
  ]) {
    const r = run(`require('node:fs').readFileSync(${JSON.stringify(file)})`);
    assert.notEqual(r.status, 0);
    assert.match(r.stderr, /does not read environment/);
  }
});
test("demo guard allows loopback server/client exchanges", () => {
  const r = run(
    `const net=require('node:net');const s=net.createServer(c=>c.end('local'));s.listen(0,'127.0.0.1',()=>{const c=net.connect(s.address().port,'127.0.0.1');c.on('data',d=>process.stdout.write(d));c.on('end',()=>s.close());});`,
  );
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.stdout, "local");
});
test("offline CSS strips quoted remote font URLs including embedded semicolons", () => {
  const { offlineCss } = require("./offline-css.cjs");
  const source =
    "@import url('https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&display=swap');\n@import './styles/tokens.css';\nbody { color: red; }";
  assert.equal(
    offlineCss(source),
    "\n@import './styles/tokens.css';\nbody { color: red; }",
  );
});

test("HTTP failures preserve status so dependency outages cannot pass as revoked access", async () => {
  const http = require("node:http"),
    { json } = require("./common.cjs");
  const server = http.createServer((req, res) => {
    res.writeHead(Number(req.url.slice(1)), {
      "content-type": "application/json",
    });
    res.end(JSON.stringify({ error: { code: "synthetic" } }));
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  try {
    for (const status of [403, 503]) {
      await assert.rejects(
        json(`http://127.0.0.1:${server.address().port}/${status}`),
        (error) =>
          error.status === status && error.response.error.code === "synthetic",
      );
    }
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
