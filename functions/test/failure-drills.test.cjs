const { test, before, after } = require("node:test"),
  assert = require("node:assert/strict");
const { seed } = require("../scripts/seed.cjs"),
  { TransportService } = require("../lib/transport"),
  { NotificationService } = require("../lib/notifications/service"),
  { ErpSyncService } = require("../lib/erp/sync"),
  { EmulatorErpGateway } = require("../lib/erp/gateway");
let state, svc, n, trip;
const driver = {
    tenantId: "tenantA",
    branchId: "branchA",
    uid: "driver1",
    role: "driver",
  },
  parent = { ...driver, uid: "parent1", role: "parent" },
  base = "tenants/tenantA/branches/branchA";
before(async () => {
  state = await seed();
  svc = new TransportService(state.db, state.rt);
  n = new NotificationService(state.db, state.rt);
});
after(async () => {
  if (trip) await svc.end(driver, trip.tripId);
  await state.db.recursiveDelete(state.db.doc("tenants/tenantA"));
  await state.app.delete();
});
test("M6 drill duplicate trip starts converge to one active identity", async () => {
  const started = await Promise.all([
    svc.start(driver, {
      busId: "bus1",
      type: "pickup",
      commandId: "m6_duplicate",
    }),
    svc.start(driver, {
      busId: "bus1",
      type: "pickup",
      commandId: "m6_duplicate",
    }),
  ]);
  assert.equal(started[0].tripId, started[1].tripId);
  trip = (
    await state.db.doc(`${base}/trips/${started[0].tripId}`).get()
  ).data();
});
test("M6 drill FCM outage retries known failures with backoff; held outbox drains once", async () => {
  await n.register(parent, {
    deviceId: "drill",
    token: "synthetic-not-an-fcm-token",
    platform: "android",
    appVersion: "0.6.0",
    locale: "en",
  });
  await n.tripChanged(undefined, trip);
  const event = (
    await state.db
      .collection(`${base}/notificationEvents`)
      .where("type", "==", "trip_started")
      .get()
  ).docs[0];
  await n.prepare(event.ref.path);
  const delivery = (await event.ref.collection("deliveries").get()).docs[0];
  assert.equal(delivery.data().status, "pending");
  await delivery.ref.update({ createdAt: Date.now() - 600000 });
  let attempts = 0;
  await n.send(
    delivery.ref.path,
    async (m) => {
      attempts++;
      return {
        responses: m.tokens.map(() => ({
          success: false,
          error: { code: "messaging/server-unavailable" },
        })),
      };
    },
    false,
  );
  let d = (await delivery.ref.get()).data();
  assert.equal(d.status, "retry");
  assert.ok(d.nextAt > Date.now());
  await n.send(
    delivery.ref.path,
    () => {
      throw Error("Must respect backoff");
    },
    false,
  );
  assert.equal(attempts, 1);
  await delivery.ref.update({ nextAt: 0 });
  await n.send(
    delivery.ref.path,
    async (m) => {
      attempts++;
      return { responses: m.tokens.map(() => ({ success: true })) };
    },
    false,
  );
  assert.equal((await delivery.ref.get()).data().status, "done");
  await n.send(
    delivery.ref.path,
    () => {
      throw Error("Duplicate send");
    },
    false,
  );
  await n.tripChanged(undefined, trip);
  assert.equal(
    (
      await state.db
        .collection(`${base}/notificationEvents`)
        .where("type", "==", "trip_started")
        .get()
    ).size,
    1,
  );
  assert.equal(attempts, 2);
});
test("M6 drill ERP outage preserves parent-readable cached student snapshot", async () => {
  const before = (
    await state.db.doc(`${base}/students/erp_student_1_1`).get()
  ).data();
  const gateway = new EmulatorErpGateway(state.db);
  gateway.getBranch = async () => {
    throw Error("Unavailable; synthetic personal content must never be logged");
  };
  await assert.rejects(
    new ErpSyncService(state.db, state.rt, gateway).reconcile(
      { tenantId: "tenantA", branchId: "branchA" },
      "m6_outage",
    ),
    /ERP sync failed/,
  );
  assert.deepEqual(
    (await state.db.doc(`${base}/students/erp_student_1_1`).get()).data(),
    before,
  );
});
test("M6 drill token rotation storm leaves one current token per device", async () => {
  for (let rotation = 0; rotation < 5; rotation++)
    await Promise.all(
      Array.from({ length: 20 }, (_, i) =>
        n.register(parent, {
          deviceId: `storm_${i}`,
          token: `synthetic-rotation-${rotation}-${i}`,
          platform: "android",
          appVersion: "0.6.0",
          locale: "en",
        }),
      ),
    );
  const devices = (
    await state.db.collection(`${base}/users/parent1/devices`).get()
  ).docs.filter((d) => d.id.startsWith("storm_"));
  assert.equal(devices.length, 20);
  assert.ok(
    devices.every((d) => d.data().token.startsWith("synthetic-rotation-4-")),
  );
});
