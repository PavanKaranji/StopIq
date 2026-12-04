const { test, before, after } = require("node:test"),
  assert = require("node:assert/strict");
const { seed } = require("../scripts/seed.cjs");
const { mockErp } = require("./fixtures/erp-server.cjs");
const { HttpErpGateway } = require("../lib/erp/http");
const {
  IdentityBridge,
  emulatorTokenSigner,
  assertBridgeAccess,
} = require("../lib/erp/bridge");
const { OutboxReceiver } = require("../lib/erp/inbound");
const { ErpSyncService } = require("../lib/erp/sync");
const { initializeApp, deleteApp } = require("firebase/app");
const {
  getAuth,
  connectAuthEmulator,
  signInWithCustomToken,
  signOut,
} = require("firebase/auth");
const {
  getFirestore,
  connectFirestoreEmulator,
  doc,
  getDocFromServer: getDoc,
  terminate,
} = require("firebase/firestore");
const {
  getDatabase,
  connectDatabaseEmulator,
  ref,
  get,
  goOffline,
} = require("firebase/database");
const { assertFails, assertSucceeds } = require("@firebase/rules-unit-testing");
let state,
  f,
  g,
  bridge,
  apps = [];
before(async () => {
  state = await seed();
  f = await mockErp();
  g = new HttpErpGateway({
    baseUrl: f.baseUrl,
    credentialId: "fixture-service",
    serviceCredential: f.credential,
    scopes: [f.scope],
  });
  await state.db
    .doc("erpSyncScopes/tenantA_branchA")
    .set({ ...f.scope, enabled: true });
  bridge = new IdentityBridge(
    state.db,
    state.rt,
    state.auth,
    f.keys,
    "stopiq:demo-stopiq",
    (s, u) => g.identity(s, u),
    async () => {},
    emulatorTokenSigner(),
  );
});
after(async () => {
  for (const app of apps) {
    await signOut(getAuth(app));
    goOffline(getDatabase(app));
    await terminate(getFirestore(app, "transport"));
    await deleteApp(app);
  }
  await f.close();
  await state.db.doc("erpSyncScopes/tenantMoved_branchMoved").delete();
  await state.app.delete();
});
async function authClient(result) {
  const app = initializeApp(
    {
      projectId: "demo-stopiq",
      apiKey: "synthetic",
      appId: "bridge",
      databaseURL: "http://127.0.0.1:9000?ns=demo-stopiq-default-rtdb",
    },
    `bridge${apps.length}`,
  );
  apps.push(app);
  const auth = getAuth(app);
  connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  await signInWithCustomToken(auth, result.customToken);
  const db = getFirestore(app, "transport");
  connectFirestoreEmulator(db, "127.0.0.1", 8080);
  const rt = getDatabase(app);
  connectDatabaseEmulator(rt, "127.0.0.1", 9000);
  return {
    auth,
    db,
    rt,
    claims: (await auth.currentUser.getIdTokenResult()).claims,
  };
}
test("B1 identity exchange mints five-minute Firebase token; real emulator sign-in, replay and foreign tenant denial", async () => {
  const token = f.token("identity"),
    result = await bridge.exchange(token, f.scope),
    payload = JSON.parse(
      Buffer.from(result.customToken.split(".")[1], "base64url"),
    );
  assert.equal(payload.exp - payload.iat, 300);
  assert.equal(result.uid, f.firebaseUid);
  const c = await authClient(result);
  assert.equal(c.claims.transport.tenantId, "tenantA");
  assert.deepEqual(c.claims.transport.guardianOf, ["student_000"]);
  await assertBridgeAccess(state.db, { uid: f.firebaseUid, token: c.claims });
  await assert.rejects(bridge.exchange(token, f.scope), /assertion_replayed/);
  await assert.rejects(
    bridge.exchange(f.token("identity"), { ...f.scope, tenantId: "foreign" }),
    /scope_mismatch/,
  );
});
test("B1 deactivated ERP user invalidates cached Firebase grant and cannot mint again", async () => {
  const result = await bridge.exchange(f.token("identity"), f.scope),
    c = await authClient(result),
    assertion = f.token("identity");
  await state.db
    .doc("tenants/tenantA/branches/branchA/students/student_000")
    .set({ ...f.scope, guardianUids: [f.firebaseUid] });
  await assertSucceeds(
    getDoc(doc(c.db, "tenants/tenantA/branches/branchA/students/student_000")),
  );
  f.state.identity = { ...f.state.identity, active: false, revision: 2 };
  await assert.rejects(
    bridge.exchange(assertion, f.scope),
    /identity_changed_or_revoked/,
  );
  await assert.rejects(
    assertBridgeAccess(state.db, { uid: f.firebaseUid, token: c.claims }),
    /revoked/,
  );
  await assertFails(
    getDoc(doc(c.db, "tenants/tenantA/branches/branchA/students/student_000")),
  );
  await assert.rejects(
    bridge.exchange(f.token("identity"), f.scope),
    /identity_changed_or_revoked/,
  );
  f.state.identity = { ...f.state.identity, active: true, revision: 3 };
});
test("B1 role changes invalidate old tokens, scoped Firestore/RTDB rules deny foreign records and expired grants", async () => {
  const first = await bridge.exchange(f.token("identity"), f.scope),
    old = await authClient(first);
  f.state.identity = {
    ...f.state.identity,
    role: "transport_admin",
    guardianLinks: [],
    revision: 4,
  };
  const second = await bridge.exchange(f.token("identity"), f.scope),
    current = await authClient(second);
  await assert.rejects(
    assertBridgeAccess(state.db, { uid: f.firebaseUid, token: old.claims }),
    /revoked/,
  );
  await state.db
    .doc("tenants/tenantA/branches/branchA/drivers/bridgeTest")
    .set({ ...f.scope });
  await assertSucceeds(
    getDoc(
      doc(current.db, "tenants/tenantA/branches/branchA/drivers/bridgeTest"),
    ),
  );
  await assertFails(
    getDoc(
      doc(current.db, "tenants/foreign/branches/branchA/drivers/bridgeTest"),
    ),
  );
  await state.rt.ref("liveTrips/tenantA/bridgeTest").set({
    access: {
      ...f.scope,
      tripId: "bridgeTest",
      status: "active",
      expiresAt: Date.now() + 60000,
      driverId: "someone",
      guardianUids: {},
    },
    position: { lat: 1, lng: 1 },
  });
  await assertSucceeds(
    get(ref(current.rt, "liveTrips/tenantA/bridgeTest/position")),
  );
  await state.db.doc(`bridgeAccess/${f.firebaseUid}`).update({ expiresAt: 0 });
  await state.rt.ref(`bridgeAccess/${f.firebaseUid}/expiresAt`).set(0);
  await assertFails(
    getDoc(
      doc(current.db, "tenants/tenantA/branches/branchA/drivers/bridgeTest"),
    ),
  );
  const token = await current.auth.currentUser.getIdToken();
  const response = await fetch(
    "http://127.0.0.1:9000/liveTrips/tenantA/bridgeTest/position.json?ns=demo-stopiq-default-rtdb&auth=" +
      encodeURIComponent(token),
  );
  assert.equal(response.status, 401);
});
test("B1 local Firebase-disabled user and ERP outage fail closed", async () => {
  await state.auth.updateUser(f.firebaseUid, { disabled: true });
  await assert.rejects(
    bridge.exchange(f.token("identity"), f.scope),
    /user_disabled/,
  );
  await state.auth.updateUser(f.firebaseUid, { disabled: false });
  f.state.failures = 10;
  await assert.rejects(bridge.exchange(f.token("identity"), f.scope));
  f.state.failures = 0;
});
test("B1 signed outbox duplicates, conflicting event IDs, nonce reuse and dead-letter recovery", async () => {
  let count = 0,
    fail = false;
  const receiver = new OutboxReceiver(
    state.db,
    f.keys,
    "stopiq:demo-stopiq",
    async () => {
      count++;
      if (fail) throw Error("private ERP error must not leak");
    },
    async () => {},
  );
  const token = f.token("outbox", { eventId: "eventB1", jti: "nonceB1" });
  assert.equal((await receiver.receive(token)).status, "processed");
  assert.equal((await receiver.receive(token)).status, "duplicate");
  assert.equal(count, 1);
  await assert.rejects(
    receiver.receive(f.token("outbox", { eventId: "eventB1", revision: 999 })),
    /event_conflict/,
  );
  await assert.rejects(
    receiver.receive(f.token("outbox", { eventId: "otherB1", jti: "nonceB1" })),
    /event_conflict/,
  );
  fail = true;
  const retry = f.token("outbox", { eventId: "failureB1" });
  await assert.rejects(receiver.receive(retry), /handler_failed/);
  const letters = await state.db.collection("erpInboundDeadLetters").get();
  assert.ok(letters.size >= 1);
  assert.ok(
    !JSON.stringify(letters.docs.map((d) => d.data())).includes(
      "private ERP error",
    ),
  );
  fail = false;
  assert.equal((await receiver.receive(retry)).status, "processed");
});
test("B1 HTTP fixture reconciliation updates snapshots idempotently and nightly registry uses same gateway", async () => {
  const sync = new ErpSyncService(state.db, state.rt, g);
  await sync.reconcile(f.scope, "b1sync");
  const before = (
    await state.db
      .doc("tenants/tenantA/branches/branchA/students/student_000")
      .get()
  ).data();
  const result = await sync.reconcile(f.scope, "b1syncAgain");
  assert.equal(result.changed, 0);
  assert.equal(before.sourceRevision, 1);
  assert.equal(before.displayName, "Synthetic 0");
  // Keep registered scopes local to this synthetic API for the scheduler service rehearsal.
  const registered = await state.db.collection("erpSyncScopes").get();
  for (const d of registered.docs)
    if (d.id !== "tenantA_branchA") await d.ref.update({ enabled: false });
  await sync.reconcileRegistered("nightly-b1");
});

test("B1 same-scope devices retain bounded grants; tenant move revokes old scope and refuses old assertion", async () => {
  f.state.identity = {
    ...f.state.identity,
    role: "transport_admin",
    guardianLinks: [],
    active: true,
    revision: 10,
  };
  const first = await bridge.exchange(f.token("identity"), f.scope),
    old = await authClient(first);
  await bridge.exchange(f.token("identity"), f.scope);
  await assertBridgeAccess(state.db, { uid: f.firebaseUid, token: old.claims });
  const oldAssertion = f.token("identity");
  await bridge.invalidate({ ...f.state.identity, active: false, revision: 11 });
  const moved = { tenantId: "tenantMoved", branchId: "branchMoved" };
  f.state.scope = moved;
  f.state.identity = { ...f.state.identity, ...moved, revision: 12 };
  f.keys[0].scopes.push(moved);
  await state.db
    .doc("erpSyncScopes/tenantMoved_branchMoved")
    .set({ ...moved, enabled: true });
  const gateway = new HttpErpGateway({
    baseUrl: f.baseUrl,
    credentialId: "fixture-service",
    serviceCredential: f.credential,
    scopes: [f.scope, moved],
  });
  const b = new IdentityBridge(
    state.db,
    state.rt,
    state.auth,
    f.keys,
    "stopiq:demo-stopiq",
    (s, u) => gateway.identity(s, u),
    async () => {},
    emulatorTokenSigner(),
  );
  const result = await b.exchange(f.token("identity", { ...moved }), moved),
    client = await authClient(result);
  assert.equal(client.claims.transport.tenantId, moved.tenantId);
  await assert.rejects(
    assertBridgeAccess(state.db, { uid: f.firebaseUid, token: old.claims }),
    /revoked/,
  );
  await assert.rejects(b.exchange(oldAssertion, moved), /scope_mismatch/);
  await assertFails(
    getDoc(
      doc(client.db, "tenants/tenantA/branches/branchA/drivers/bridgeTest"),
    ),
  );
});

test("B1 notification identity survives app-grant expiry but is removed by ERP revocation", async () => {
  const { notificationAuthority } = require("../lib/erp/authority");
  const current = await notificationAuthority(state.db, f.firebaseUid, {});
  assert.equal(current.tenantId, "tenantMoved");
  await state.db.doc(`bridgeAccess/${f.firebaseUid}`).update({ expiresAt: 0 });
  assert.equal(
    (await notificationAuthority(state.db, f.firebaseUid, {})).active,
    true,
  );
  await bridge.invalidate({ ...f.state.identity, active: false, revision: 13 });
  assert.deepEqual(
    await notificationAuthority(state.db, f.firebaseUid, {}),
    {},
  );
});

test("B1 outbox lease prevents simultaneous processing and a fresh retry acknowledges the same event", async () => {
  let release, started;
  const ready = new Promise((r) => (started = r)),
    gate = new Promise((r) => (release = r));
  let calls = 0;
  const receiver = new OutboxReceiver(
    state.db,
    f.keys,
    "stopiq:demo-stopiq",
    async () => {
      calls++;
      started();
      await gate;
    },
    async () => {},
  );
  const fields = {
    eventId: "concurrentB1",
    occurredAt: "2026-12-04T00:00:00.000Z",
    revision: 1,
  };
  const first = receiver.receive(f.token("outbox", fields));
  await ready;
  try {
    await assert.rejects(
      receiver.receive(f.token("outbox", fields)),
      /event_busy/,
    );
  } finally {
    release();
  }
  await first;
  assert.equal(
    (await receiver.receive(f.token("outbox", fields))).status,
    "duplicate",
  );
  assert.equal(calls, 1);
});
