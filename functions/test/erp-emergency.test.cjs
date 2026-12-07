const { test, before, after } = require("node:test"),
  assert = require("node:assert/strict"),
  fs = require("node:fs");
const { seed } = require("../scripts/seed.cjs");
const {
  emergencyRevoke,
  transportEmergencyRevoke,
} = require("../lib/erp/emergency");
const {
  IdentityBridge,
  emulatorTokenSigner,
  assertBridgeAccess,
} = require("../lib/erp/bridge");
const { mockErp } = require("./fixtures/erp-server.cjs");
const { notificationAuthority } = require("../lib/erp/authority");
let state, f, bridge;
const caller = {
  uid: "b31-admin",
  token: { tenantId: "tenantA", branchId: "branchA", role: "transport_admin" },
};
before(async () => {
  state = await seed();
  f = await mockErp();
  f.state.identity = {
    ...f.state.identity,
    role: "driver",
    guardianLinks: [],
    revision: 500,
  };
  await state.db
    .doc("erpSyncScopes/tenantA_branchA")
    .set({ ...f.scope, enabled: true });
  bridge = new IdentityBridge(
    state.db,
    state.rt,
    state.auth,
    f.keys,
    "stopiq:demo-stopiq",
    async () => f.state.identity,
    async () => {},
    emulatorTokenSigner(),
  );
});
after(async () => {
  for (const name of [
    "bridgeAccess",
    "erpBridgeIdentities",
    "erpIdentityLocks",
    "transportEmergencyRevocations",
  ])
    await state.db.doc(`${name}/${f.firebaseUid}`).delete();
  await state.rt.ref(`bridgeAccess/${f.firebaseUid}`).remove();
  await state.rt.ref(`transportEmergencyRevocations/${f.firebaseUid}`).remove();
  await state.auth.deleteUser(f.firebaseUid).catch(() => {});
  await f.close();
  await state.app.delete();
});
async function session() {
  const minted = await bridge.exchange(f.token("identity"), f.scope);
  const r = await fetch(
    "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=synthetic",
    {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        token: minted.customToken,
        returnSecureToken: true,
      }),
    },
  );
  assert.equal(r.status, 200);
  return r.json();
}
async function read(token) {
  return fetch(
    `http://127.0.0.1:9000/liveTrips/tenantA/b31trip/position.json?ns=demo-stopiq-default-rtdb&auth=${encodeURIComponent(token)}`,
  );
}
test("B3.1 emergency defaults off; role and cross-tenant/branch attempts denied", async () => {
  await session();
  const old = process.env.STOPIQ_ACCESS_ENABLED;
  delete process.env.STOPIQ_ACCESS_ENABLED;
  try {
    await assert.rejects(
      transportEmergencyRevoke.run({
        auth: caller,
        data: { uid: f.firebaseUid, reason: "safety" },
      }),
      (e) => e.code === "failed-precondition",
    );
  } finally {
    if (old !== undefined) process.env.STOPIQ_ACCESS_ENABLED = old;
  }
  for (const token of [
    { ...caller.token, role: "parent" },
    { ...caller.token, role: "driver" },
    { ...caller.token, tenantId: "other" },
    { ...caller.token, branchId: "other" },
  ])
    await assert.rejects(
      emergencyRevoke(
        state.db,
        state.rt,
        state.auth,
        { ...caller, token },
        { uid: f.firebaseUid, reason: "safety" },
      ),
    );
  await assert.rejects(
    emergencyRevoke(state.db, state.rt, state.auth, caller, {
      uid: "legacy-user",
      reason: "safety",
    }),
    (e) => e.code === "invalid-argument",
  );
  assert.equal(
    (await state.db.doc(`transportEmergencyRevocations/${f.firebaseUid}`).get())
      .exists,
    false,
  );
});
test("B3.1 emergency cuts cached tokens and prevents renewed grants; measured latency", async () => {
  const samples = [];
  for (let i = 0; i < 10; i++) {
    // Test-only fixture reset; no unblock API is added.
    await state.db
      .doc(`transportEmergencyRevocations/${f.firebaseUid}`)
      .delete();
    await state.rt
      .ref(`transportEmergencyRevocations/${f.firebaseUid}`)
      .remove();
    const signed = await session();
    await state.rt.ref("liveTrips/tenantA/b31trip").set({
      access: {
        ...f.scope,
        driverId: f.firebaseUid,
        status: "active",
        expiresAt: Date.now() + 3600000,
      },
      position: { lat: 1, lng: 1 },
    });
    assert.equal((await read(signed.idToken)).status, 200);
    const start = performance.now();
    await emergencyRevoke(state.db, state.rt, state.auth, caller, {
      uid: f.firebaseUid,
      reason: "safety",
    });
    assert.equal((await read(signed.idToken)).status, 401);
    samples.push(performance.now() - start);
    assert.equal(
      (await state.auth.getUser(f.firebaseUid)).customClaims.transport.role,
      undefined,
    );
    assert.equal(
      (
        await state.db
          .doc(`transportEmergencyRevocations/${f.firebaseUid}`)
          .get()
      ).data().status,
      "complete",
    );
    await assert.rejects(
      bridge.exchange(f.token("identity"), f.scope),
      /emergency_revoked/,
    );
    await assert.rejects(
      assertBridgeAccess(state.db, {
        uid: f.firebaseUid,
        token: { transport: f.scope },
      }),
    );
    assert.deepEqual(await notificationAuthority(state.db, f.firebaseUid), {});
  }
  const sorted = [...samples].sort((a, b) => a - b);
  const result = {
    samples: 10,
    unit: "ms",
    boundary: "emergency invocation to cached RTDB token denied",
    median: sorted[4],
    p95: sorted[9],
    max: sorted[9],
    samplesMs: samples,
    node: process.version,
  };
  fs.writeFileSync(
    "/tmp/stopiq-b31-emergency-latency.json",
    JSON.stringify(result, null, 2),
  );
  console.log(JSON.stringify(result));
  await bridge.invalidate(f.state.identity);
  await assert.rejects(
    bridge.exchange(f.token("identity"), f.scope),
    /emergency_revoked/,
  );
});
test("B3.1 provider failure keeps the block; retry completes idempotently", async () => {
  const auth = {
    getUser: async () => {
      throw Error("synthetic Auth lookup outage");
    },
    setCustomUserClaims: (...args) => state.auth.setCustomUserClaims(...args),
    revokeRefreshTokens: async () => {
      throw Error("synthetic provider outage");
    },
  };
  await assert.rejects(
    emergencyRevoke(state.db, state.rt, auth, caller, {
      uid: f.firebaseUid,
      reason: "safety",
    }),
    (e) => e.code === "unavailable",
  );
  assert.equal(
    (
      await state.db.doc(`transportEmergencyRevocations/${f.firebaseUid}`).get()
    ).data().status,
    "blocking",
  );
  assert.equal(
    (
      await state.rt
        .ref(`transportEmergencyRevocations/${f.firebaseUid}/blocked`)
        .get()
    ).val(),
    true,
  );
  await emergencyRevoke(state.db, state.rt, state.auth, caller, {
    uid: f.firebaseUid,
    reason: "safety",
  });
  assert.equal(
    (
      await state.db.doc(`transportEmergencyRevocations/${f.firebaseUid}`).get()
    ).data().status,
    "complete",
  );
});
