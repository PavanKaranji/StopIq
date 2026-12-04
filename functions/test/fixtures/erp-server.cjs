// Synthetic only. No database, env credentials, email or cloud client.
const http = require("node:http");
const { randomUUID, generateKeyPairSync, sign } = require("node:crypto");
const scope = { tenantId: "tenantA", branchId: "branchA" };
const subject = "11111111-1111-4111-8111-111111111111";
const firebaseUid = `vn_${subject}`;
const credential = "synthetic-service-credential-only-000000000000";
function signed(payload, privateKey, kid = "fixture-key") {
  const enc = (x) => Buffer.from(JSON.stringify(x)).toString("base64url");
  const body = `${enc({ alg: "EdDSA", typ: "JWT", kid })}.${enc(payload)}`;
  return `${body}.${sign(null, Buffer.from(body), privateKey).toString("base64url")}`;
}
async function mockErp({ count = 3 } = {}) {
  const pair = generateKeyPairSync("ed25519");
  const state = {
    revision: 1,
    failures: 0,
    delay: 0,
    malformed: false,
    crossScope: false,
    cursorLoop: false,
    calls: 0,
    commands: new Map(),
    identity: {
      ...scope,
      subject,
      firebaseUid,
      active: true,
      role: "parent",
      revision: 1,
      guardianLinks: [{ studentId: "student_000", firebaseUid }],
    },
  };
  const students = Array.from({ length: count }, (_, i) => ({
    ...scope,
    studentId: `student_${String(i).padStart(3, "0")}`,
    displayName: `Synthetic ${i}`,
    classId: "classA",
    photoUrl: null,
    active: true,
    revision: 1,
    updatedAt: "2026-12-04T00:00:00.000Z",
    transport: null,
  }));
  const server = http.createServer(async (req, res) => {
    state.calls++;
    const send = (code, data) => {
      res.writeHead(code, { "content-type": "application/json" });
      res.end(JSON.stringify(data));
    };
    if (
      req.headers.authorization !== `Bearer ${credential}` ||
      req.headers["x-stopiq-key-id"] !== "fixture-service"
    )
      return send(401, { error: { code: "unauthorized", retryable: false } });
    if (state.failures-- > 0)
      return send(503, { error: { code: "unavailable", retryable: true } });
    if (state.delay) await new Promise((r) => setTimeout(r, state.delay));
    const url = new URL(req.url, "http://127.0.0.1");
    const activeScope = state.scope ?? scope;
    const base = `/api/integrations/stopiq/v1/tenants/${activeScope.tenantId}/branches/${activeScope.branchId}`;
    if (!url.pathname.startsWith(base + "/"))
      return send(403, { error: { code: "scope_denied", retryable: false } });
    if (state.malformed) return send(200, { wrong: true });
    const stamp = state.crossScope
      ? { tenantId: "foreign", branchId: "branchA" }
      : activeScope;
    const path = url.pathname.slice(base.length);
    if (path === "/branch")
      return send(200, {
        ...stamp,
        name: "Synthetic branch",
        academicYearId: "yearA",
        revision: state.revision,
        updatedAt: "2026-12-04T00:00:00.000Z",
      });
    if (path === "/students") {
      if (Number(url.searchParams.get("revision")) !== state.revision)
        return send(409, {
          error: { code: "snapshot_changed", retryable: false },
        });
      const after = url.searchParams.get("after") || "",
        rows = students.filter((s) => s.studentId > after).slice(0, 100);
      return send(200, {
        ...stamp,
        revision: state.revision,
        students: rows,
        nextCursor: state.cursorLoop
          ? after
          : rows.length === 100
            ? rows.at(-1).studentId
            : null,
      });
    }
    if (path === "/classes")
      return send(200, {
        ...stamp,
        revision: state.revision,
        classes: [{ ...scope, classId: "classA", name: "1 A" }],
      });
    if (path.endsWith("/guardians"))
      return send(200, {
        ...stamp,
        revision: state.revision,
        studentId: path.split("/")[2],
        guardians: [{ subject, firebaseUid }],
      });
    if (path.startsWith("/identities/"))
      return send(200, { ...state.identity, ...stamp });
    if (path === "/staff")
      return send(200, { ...stamp, items: [], nextCursor: null });
    if (path.endsWith("/transport"))
      return send(200, {
        ...stamp,
        revision: state.revision,
        assignment:
          students.find((s) => s.studentId === path.split("/")[2])?.transport ??
          null,
      });
    if (path === "/transport-assignments" && req.method === "POST") {
      let raw = "";
      for await (const c of req) raw += c;
      const body = JSON.parse(raw),
        key = req.headers["idempotency-key"];
      if (!key) return send(422, { error: { code: "idempotency_required" } });
      if (state.commands.has(key) && state.commands.get(key) !== raw)
        return send(409, { error: { code: "idempotency_conflict" } });
      if (!state.commands.has(key)) {
        state.commands.set(key, raw);
        state.revision++;
        for (const link of body.links) {
          const s = students.find((s) => s.studentId === link.studentId);
          if (s) s.transport = link;
        }
      }
      return send(200, { ...stamp, commandId: key, revision: state.revision });
    }
    return send(404, { error: { code: "not_found", retryable: false } });
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  return {
    state,
    students,
    scope,
    subject,
    firebaseUid,
    credential,
    server,
    baseUrl: `http://127.0.0.1:${server.address().port}`,
    keys: [
      {
        kid: "fixture-key",
        publicKey: pair.publicKey.export({ type: "spki", format: "pem" }),
        scopes: [scope],
        purposes: ["identity", "outbox"],
        notBefore: 0,
        notAfter: 4102444800,
      },
    ],
    token(kind, extra = {}) {
      const now = Math.floor(Date.now() / 1000);
      return signed(
        {
          ...scope,
          iss: "vidyanexus-erp",
          aud: "stopiq:demo-stopiq",
          kind,
          iat: now,
          exp: now + 60,
          jti: randomUUID(),
          ...(kind === "identity"
            ? { identity: state.identity }
            : {
                eventId: randomUUID(),
                entity: "student",
                revision: state.revision,
                occurredAt: new Date().toISOString(),
              }),
          ...extra,
        },
        pair.privateKey,
      );
    },
    async close() {
      server.closeAllConnections();
      await new Promise((r) => server.close(r));
    },
  };
}
module.exports = { mockErp, scope, subject, firebaseUid, credential, signed };
