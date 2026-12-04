const { test } = require("node:test"),
  assert = require("node:assert/strict");
const { mockErp } = require("./fixtures/erp-server.cjs");
const { HttpErpGateway } = require("../lib/erp/http");
const { verifyErpContract } = require("../lib/erp/contract");
const { verifyEnvelope } = require("../lib/erp/signed");
function gateway(f, extra = {}) {
  return new HttpErpGateway({
    baseUrl: f.baseUrl,
    credentialId: "fixture-service",
    serviceCredential: f.credential,
    scopes: [f.scope],
    sleep: async () => {},
    ...extra,
  });
}
test("B1 HTTP gateway passes common contract across 205 synthetic students and three keyset pages", async () => {
  const f = await mockErp({ count: 205 });
  try {
    const result = await verifyErpContract(gateway(f), f.scope, {
      studentIds: f.students.map((s) => s.studentId),
      guardianUids: Object.fromEntries(
        f.students.map((s) => [s.studentId, [f.firebaseUid]]),
      ),
    });
    assert.equal(result.students.length, 205);
    assert.equal(result.students[0].photoUrl, null);
  } finally {
    await f.close();
  }
});
test("B1 HTTP retry/timeout bounds, credential rejection and scope mismatch fail closed", async () => {
  const f = await mockErp();
  try {
    f.state.failures = 2;
    await gateway(f).getBranch(f.scope);
    assert.equal(f.state.calls, 3);
    f.state.delay = 100;
    await assert.rejects(
      gateway(f, { timeoutMs: 10, attempts: 2 }).getBranch(f.scope),
      /unavailable/,
    );
    f.state.delay = 0;
    const before = f.state.calls;
    await assert.rejects(
      gateway(f, { serviceCredential: "x".repeat(40) }).getBranch(f.scope),
      /401/,
    );
    assert.equal(f.state.calls, before + 1);
    await assert.rejects(
      gateway(f).getBranch({ ...f.scope, tenantId: "foreign" }),
      /scope_denied/,
    );
    f.state.crossScope = true;
    await assert.rejects(gateway(f).getBranch(f.scope), /scope_mismatch/);
    f.state.crossScope = false;
    f.state.malformed = true;
    await assert.rejects(gateway(f).getBranch(f.scope));
  } finally {
    await f.close();
  }
});
test("B1 HTTP pagination and branch revision conflicts cannot silently truncate reconciliation", async () => {
  const f = await mockErp();
  try {
    const g = gateway(f);
    await g.getBranch(f.scope);
    f.state.revision++;
    await assert.rejects(g.getStudentsByBranch(f.scope), /409/);
    await g.getBranch(f.scope);
    f.state.cursorLoop = true;
    await assert.rejects(
      g.getStudentsByBranch(f.scope),
      /pagination_invalid|Invalid string/,
    );
  } finally {
    await f.close();
  }
});
test("B1 assignment reads/writes use scope and stable idempotency keys; conflicting replay is rejected", async () => {
  const f = await mockErp();
  try {
    const g = gateway(f),
      link = {
        studentId: "student_000",
        routeId: "routeA",
        pickupStopId: "stopA",
        dropStopId: "stopB",
        academicYearId: "yearA",
        status: "active",
      };
    await g.assign(f.scope, [link], "command1");
    await g.assign(f.scope, [link], "command1");
    assert.equal(f.state.commands.size, 1);
    assert.equal(f.state.revision, 2);
    assert.equal(
      (await g.assignment(f.scope, link.studentId, "yearA")).assignment.routeId,
      "routeA",
    );
    await assert.rejects(
      g.assign(f.scope, [{ ...link, routeId: "routeB" }], "command1"),
      /409/,
    );
  } finally {
    await f.close();
  }
});
test("B1 signed envelopes reject expiry, future issue, wrong audience, key rotation, altered payload and foreign scope", async () => {
  const f = await mockErp();
  try {
    const now = Math.floor(Date.now() / 1000),
      verify = (t) =>
        verifyEnvelope(t, "identity", f.keys, "stopiq:demo-stopiq");
    assert.equal(verify(f.token("identity")).kind, "identity");
    for (const change of [
      { exp: now - 1 },
      { iat: now + 20, exp: now + 60 },
      { aud: "other" },
      { tenantId: "foreign" },
      { exp: now + 300 },
    ])
      assert.throws(() => verify(f.token("identity", change)));
    assert.throws(() =>
      verifyEnvelope(
        f.token("identity"),
        "identity",
        [{ ...f.keys[0], notAfter: now - 1 }],
        "stopiq:demo-stopiq",
      ),
    );
    const token = f.token("identity").split(".");
    token[1] = Buffer.from(JSON.stringify({ bad: true })).toString("base64url");
    assert.throws(() => verify(token.join(".")));
  } finally {
    await f.close();
  }
});
module.exports = { gateway };

test("B1 custom token has a verifiable RS256 signature and five-minute lifetime", async () => {
  const { generateKeyPairSync, sign, verify } = require("node:crypto");
  const { mintShortCustomToken } = require("../lib/erp/bridge");
  const { privateKey, publicKey } = generateKeyPairSync("rsa", {
    modulusLength: 2048,
  });
  const token = await mintShortCustomToken(
    {
      account: "fixture@demo-stopiq.iam.gserviceaccount.com",
      sign: async (data) => sign("RSA-SHA256", data, privateKey),
    },
    "vn_11111111-1111-4111-8111-111111111111",
    { transport: { tenantId: "tenantA" } },
    1000,
  );
  const [header, body, signature] = token.split(".");
  assert.equal(JSON.parse(Buffer.from(header, "base64url")).alg, "RS256");
  assert.equal(JSON.parse(Buffer.from(body, "base64url")).exp, 1300);
  assert.equal(
    verify(
      "RSA-SHA256",
      Buffer.from(`${header}.${body}`),
      publicKey,
      Buffer.from(signature, "base64url"),
    ),
    true,
  );
});

test("B1 HTTP boundary validates method/body and refuses a non-demo runtime without reaching dependencies", async () => {
  const {
    integrationHandler,
    localIntegrationRuntime,
  } = require("../lib/erp/endpoints");
  function response() {
    return {
      statusCode: 0,
      body: null,
      headers: {},
      setHeader(k, v) {
        this.headers[k] = v;
      },
      status(s) {
        this.statusCode = s;
        return this;
      },
      json(v) {
        this.body = v;
      },
    };
  }
  let r = response();
  await integrationHandler("identity")({ method: "GET", body: {} }, r);
  assert.equal(r.statusCode, 405);
  r = response();
  await integrationHandler("identity")(
    { method: "POST", body: { role: "transport_admin" } },
    r,
  );
  assert.equal(r.statusCode, 422);
  const previous = process.env.GCLOUD_PROJECT;
  try {
    process.env.GCLOUD_PROJECT = "forbidden-live-project";
    assert.throws(() => localIntegrationRuntime(), /local_runtime_required/);
    r = response();
    await integrationHandler("identity")(
      {
        method: "POST",
        body: {
          tenantId: "tenantA",
          branchId: "branchA",
          assertion: "synthetic",
        },
      },
      r,
    );
    assert.equal(r.statusCode, 503);
    assert.equal(r.headers["Cache-Control"], "no-store");
  } finally {
    if (previous === undefined) delete process.env.GCLOUD_PROJECT;
    else process.env.GCLOUD_PROJECT = previous;
  }
});
