const { test, before } = require("node:test");
const assert = require("node:assert/strict");
const {
  eventTypes,
  eventKey,
  detectStop,
  defaults,
  render,
  recipients,
  inQuietHours,
  scheduledDelay,
} = require("../lib/notifications/domain");
test("all notification templates render in English and Kannada", () => {
  for (const language of ["en", "kn"])
    for (const type of eventTypes) {
      const r = render(type, language, {
        bus: "B1",
        students: "Anu, Ravi",
        stop: "School",
        eta: 3,
        message: "Notice",
      });
      assert.ok(r.title && r.body);
      assert.ok(!/[{}]/.test(r.body));
      if (language === "kn" && type !== "admin_broadcast")
        assert.match(r.body, /[\u0C80-\u0CFF]/);
    }
});
test("crossing uses two samples, an exit band and permanent trip latches", () => {
  let r = detectStop({}, 700, 5, defaults);
  assert.deepEqual(r.events, []);
  r = detectStop(r.state, 700, 5.5, defaults);
  assert.equal(r.state.candidate, 1);
  r = detectStop(r.state, 700, 4.9, defaults);
  assert.deepEqual(r.events, ["bus_approaching"]);
  for (const eta of [9, 4, 6, 4]) {
    r = detectStop(r.state, 700, eta, defaults);
    assert.deepEqual(r.events, []);
  }
  r = detectStop(r.state, 20, 0, defaults);
  assert.deepEqual(r.events, ["bus_arrived"]);
  assert.deepEqual(detectStop(r.state, 20, 0, defaults).events, []);
  assert.deepEqual(detectStop({}, 10, 0, defaults).events, [
    "bus_approaching",
    "bus_arrived",
  ]);
  assert.equal(
    detectStop({ candidate: 1 }, 900, 9, defaults).state.candidate,
    0,
  );
});
test("event keys scope retries and distinguish stops/commands/tenants", () => {
  const key = eventKey("t", "b", "trip", "s", "bus_approaching");
  assert.equal(key, eventKey("t", "b", "trip", "s", "bus_approaching"));
  assert.notEqual(key, eventKey("t", "b", "trip", "s2", "bus_approaching"));
  assert.notEqual(key, eventKey("x", "b", "trip", "s", "bus_approaching"));
});
test("one guardian receives grouped names, respecting child mutes and quiet hours", () => {
  const e = { type: "bus_approaching", studentIds: [] },
    children = [
      { studentId: "a", guardianUids: ["p", "p"] },
      { studentId: "b", guardianUids: ["p"] },
      { studentId: "c", guardianUids: ["q"] },
    ];
  const now = Date.parse("2026-11-28T18:00:00Z"),
    quiet = {
      enabled: true,
      start: "22:00",
      end: "06:00",
      timeZone: "Asia/Kolkata",
    };
  assert.equal(recipients(e, children, {}, now).get("p").length, 2);
  assert.equal(
    recipients(e, children, { p: { mutedChildren: ["a"] } }, now).get("p")
      .length,
    1,
  );
  assert.equal(
    recipients(
      e,
      children,
      { p: { events: { bus_approaching: false } } },
      now,
    ).has("p"),
    false,
  );
  assert.equal(recipients(e, children, { p: { quiet } }, now).has("p"), false);
  assert.equal(
    recipients(
      { ...e, type: "sos_alert" },
      children,
      { p: { quiet, mutedChildren: ["a", "b"] } },
      now,
    ).get("p").length,
    2,
  );
  assert.equal(
    inQuietHours({ quiet }, Date.parse("2026-11-28T05:00:00Z")),
    false,
  );
  assert.equal(
    inQuietHours(
      { quiet: { ...quiet, start: "09:00", end: "17:00" } },
      Date.parse("2026-11-28T05:00:00Z"),
    ),
    true,
  );
});
test("delay compares schedule in tenant time zone including overnight trips", () => {
  assert.equal(
    scheduledDelay(
      "2026-11-28T02:00:00Z",
      "08:00",
      600,
      Date.parse("2026-11-28T02:45:00Z"),
      "Asia/Kolkata",
    ),
    25,
  );
  assert.equal(
    scheduledDelay(
      "2026-11-28T18:00:00Z",
      "00:10",
      0,
      Date.parse("2026-11-28T18:50:00Z"),
      "Asia/Kolkata",
    ),
    10,
  );
});
const enabled = !!process.env.FIRESTORE_EMULATOR_HOST;
let service, db, rt, auth, base, trip;
before(async () => {
  if (!enabled) return;
  const { initializeApp } = require("firebase-admin/app");
  const app = initializeApp(
    {
      projectId: "demo-stopiq",
      databaseURL: "http://127.0.0.1:9000?ns=demo-stopiq-default-rtdb",
    },
    "notifications-tests",
  );
  db = require("firebase-admin/firestore").getFirestore(app, "transport");
  rt = require("firebase-admin/database").getDatabase(app);
  auth = require("firebase-admin/auth").getAuth(app);
  // Service verifies claims using default app, as in deployed Functions.
  const apps = require("firebase-admin/app");
  if (!apps.getApps().some((a) => a.name === "[DEFAULT]"))
    apps.initializeApp({ projectId: "demo-stopiq" });
  service = new (require("../lib/notifications/service").NotificationService)(
    db,
    rt,
  );
  base = "tenants/notifyTenant/branches/main";
  trip = {
    tenantId: "notifyTenant",
    branchId: "main",
    tripId: "m4trip",
    routeId: "r",
    busId: "b",
    driverId: "m4driver",
    status: "in_progress",
    startedAt: new Date().toISOString(),
    stops: [
      {
        stopId: "s",
        name: "Stop",
        lat: 13,
        lng: 77,
        sequence: 1,
        scheduledTime: "08:00",
      },
    ],
  };
  await db.doc(`${base}/trips/m4trip`).set(trip);
  for (const [uid, role] of [
    ["m4parent", "parent"],
    ["m4admin", "transport_admin"],
    ["m4driver", "driver"],
  ]) {
    await auth.createUser({ uid }).catch(() => {});
    await auth.setCustomUserClaims(uid, {
      tenantId: "notifyTenant",
      branchId: "main",
      role,
    });
    await db
      .doc(`${base}/users/${uid}`)
      .set({ tenantId: "notifyTenant", branchId: "main", role, uid });
  }
  for (const studentId of ["a", "b"]) {
    await db.doc(`${base}/students/${studentId}`).set({
      tenantId: "notifyTenant",
      branchId: "main",
      routeId: "r",
      displayName: studentId,
      guardianUids: ["m4parent"],
    });
    await db
      .doc(`${base}/trips/m4trip/attendance/${studentId}`)
      .set({ studentId, stopId: "s" });
  }
});
test(
  "emulator: durable full-trip events dedupe, grouped fanout, token rotation, retries and pruning",
  { skip: !enabled },
  async () => {
    const scope = {
      tenantId: "notifyTenant",
      branchId: "main",
      uid: "m4parent",
      role: "parent",
    };
    for (const deviceId of ["one", "two"])
      await service.register(scope, {
        deviceId,
        token: `token_${deviceId}_00000000`,
        platform: "android",
        appVersion: "1",
        locale: "en",
      });
    await service.tripChanged(undefined, trip);
    await service.tripChanged(undefined, trip);
    const live = rt.ref("liveTrips/notifyTenant/m4trip");
    for (const [seq, lat] of [
      [1, 13.002],
      [2, 13.0018],
      [3, 13.0001],
    ]) {
      await live.set({
        access: { branchId: "main", status: "active" },
        position: { seq, lat, lng: 77, capturedAt: Date.now() },
        eta: { stops: { s: { etaMinutes: 4, etaSeconds: 240 } } },
      });
      await service.position("notifyTenant", "m4trip");
      await service.position("notifyTenant", "m4trip");
    }
    for (const to of ["boarded", "deboarded"]) {
      const record = { commandId: to, to, stopId: "s", studentId: "a" };
      for (const studentId of ["a", "b"])
        await db
          .doc(`${base}/trips/m4trip/events/${to}_${studentId}`)
          .set({ ...record, studentId });
      await service.attendance(trip, record);
      await service.attendance(trip, record);
    }
    await service.tripChanged(trip, { ...trip, status: "completed" });
    let events = (
      await db
        .collection(`${base}/notificationEvents`)
        .orderBy("createdAt")
        .get()
    ).docs;
    assert.deepEqual(
      events.map((d) => d.data().type).filter((t) => t !== "trip_delayed"),
      [
        "trip_started",
        "bus_approaching",
        "bus_arrived",
        "student_boarded",
        "student_dropped",
        "trip_ended",
      ],
    );
    for (const e of events) {
      await service.prepare(e.ref.path);
      await service.prepare(e.ref.path);
      const ds = (await e.ref.collection("deliveries").get()).docs;
      assert.equal(ds.length, 1);
      assert.match(ds[0].data().body, /a, b/);
      await service.send(
        ds[0].ref.path,
        () => {
          throw Error("dry run must not call FCM");
        },
        true,
      );
      await service.send(
        ds[0].ref.path,
        () => {
          throw Error("must not resend");
        },
        true,
      );
      assert.equal((await ds[0].ref.get()).data().wouldSend, 2);
    }
    assert.equal(
      (await db.collection(`${base}/users/m4parent/inbox`).get()).size,
      events.length,
    );
    const key = await service.emit(
        { ...service.event(trip, "route_changed") },
        "retry-test",
      ),
      eventPath = `${base}/notificationEvents/${key}`;
    await service.prepare(eventPath);
    const delivery = (await db.collection(`${eventPath}/deliveries`).get())
      .docs[0];
    let calls = 0;
    await service.send(
      delivery.ref.path,
      async (m) => {
        calls++;
        assert.equal(m.tokens.length, 2);
        return {
          responses: [
            {
              success: false,
              error: { code: "messaging/registration-token-not-registered" },
            },
            { success: false, error: { code: "messaging/server-unavailable" } },
          ],
        };
      },
      false,
    );
    assert.equal((await delivery.ref.get()).data().status, "retry");
    assert.equal(
      (await db.collection(`${base}/users/m4parent/devices`).get()).size,
      1,
    );
    await delivery.ref.update({ nextAt: 0 });
    await service.send(
      delivery.ref.path,
      async (m) => {
        calls++;
        assert.equal(m.tokens.length, 1);
        return { responses: [{ success: true }] };
      },
      false,
    );
    assert.equal(calls, 2);
    assert.equal((await delivery.ref.get()).data().accepted, 1);
    await service.unregister(scope, { deviceId: "two" });
    assert.equal(
      (await db.collection(`${base}/users/m4parent/devices`).get()).size,
      0,
    );
  },
);
require("node:test").after(async () => {
  if (enabled)
    await Promise.all(
      require("firebase-admin/app")
        .getApps()
        .map((a) => a.delete()),
    );
});
test(
  "emulator: notification rules isolate inboxes, preferences, tokens and audit",
  { skip: !enabled },
  async () => {
    const { initializeApp, deleteApp } = require("firebase/app"),
      f = require("firebase/firestore");
    const app = initializeApp(
      { projectId: "demo-stopiq", apiKey: "fake" },
      "notification-rules",
    );
    const client = f.getFirestore(app, "transport");
    f.connectFirestoreEmulator(client, "127.0.0.1", 8080, {
      mockUserToken: {
        sub: "m4parent",
        tenantId: "notifyTenant",
        branchId: "main",
        role: "parent",
      },
    });
    const {
      assertFails,
      assertSucceeds,
    } = require("@firebase/rules-unit-testing");
    try {
      const own = `${base}/users/m4parent/inbox/test`,
        other = `${base}/users/m4admin/inbox/test`;
      await db.doc(own).set({ read: false, body: "own" });
      await db.doc(other).set({ read: false, body: "admin" });
      await assertSucceeds(f.getDoc(f.doc(client, own)));
      await assertSucceeds(f.updateDoc(f.doc(client, own), { read: true }));
      await assertFails(f.getDoc(f.doc(client, other)));
      await assertFails(f.updateDoc(f.doc(client, own), { body: "forged" }));
      await assertFails(
        f.setDoc(f.doc(client, `${base}/users/m4parent/devices/forged`), {
          token: "fake",
          role: "transport_admin",
        }),
      );
      await assertFails(
        f.getDocs(f.collection(client, `${base}/notificationEvents`)),
      );
      await assertFails(
        f.setDoc(f.doc(client, `${base}/notificationEvents/forged`), {
          type: "sos_alert",
        }),
      );
    } finally {
      await deleteApp(app);
    }
  },
);
test(
  "emulator: SOS admin-only, broadcasts limited, guardian revocation suppresses queued delivery",
  { skip: !enabled },
  async () => {
    const parent = {
        tenantId: "notifyTenant",
        branchId: "main",
        uid: "m4parent",
        role: "parent",
      },
      admin = { ...parent, uid: "m4admin", role: "transport_admin" };
    await assert.rejects(() =>
      service.broadcast(parent, {
        commandId: "forbidden",
        scope: "branch",
        message: "No",
        confirm: true,
      }),
    );
    await assert.rejects(() =>
      service.broadcast(admin, {
        commandId: "all",
        scope: "all",
        message: "No",
        confirm: true,
      }),
    );
    const command = {
      commandId: "broadcast1",
      scope: "branch",
      message: "Hello",
      confirm: true,
    };
    await service.broadcast(admin, command);
    await service.broadcast(admin, command);
    await assert.rejects(
      () => service.broadcast(admin, { ...command, commandId: "broadcast2" }),
      (e) => e.code === "resource-exhausted",
    );
    const sos = await service.sos(
      { ...parent, uid: "m4driver", role: "driver" },
      { tripId: "m4trip", commandId: "sos1", message: "Help" },
    );
    const sosPath = `${base}/notificationEvents/${sos.eventKey}`;
    await service.prepare(sosPath);
    assert.deepEqual(
      (await db.collection(`${sosPath}/deliveries`).get()).docs.map(
        (d) => d.data().uid,
      ),
      ["m4admin"],
    );
    const key = await service.emit(
        service.event(trip, "trip_ended"),
        "revocation",
      ),
      path = `${base}/notificationEvents/${key}`;
    await service.prepare(path);
    for (const id of ["a", "b"])
      await db.doc(`${base}/students/${id}`).update({ guardianUids: [] });
    const d = (await db.collection(`${path}/deliveries`).get()).docs[0];
    await service.send(
      d.ref.path,
      () => {
        throw Error("Revoked parent must not receive");
      },
      false,
    );
    assert.equal((await d.ref.get()).data().status, "suppressed");
  },
);
test(
  "emulator: rotated tokens survive old ownership and ambiguous sends never replay",
  { skip: !enabled },
  async () => {
    const parent = {
        tenantId: "notifyTenant",
        branchId: "main",
        uid: "m4parent",
        role: "parent",
      },
      driver = { ...parent, uid: "m4driver", role: "driver" };
    const device = (deviceId, token) => ({
      deviceId,
      token,
      platform: "android",
      appVersion: "1",
      locale: "kn",
    });
    await service.register(parent, device("phone", "old_rotation_token"));
    await service.register(parent, device("phone", "new_rotation_token"));
    await service.register(driver, device("driverphone", "old_rotation_token"));
    assert.equal(
      (await db.doc(`${base}/users/m4parent/devices/phone`).get()).data().token,
      "new_rotation_token",
    );
    for (const id of ["a", "b"])
      await db
        .doc(`${base}/students/${id}`)
        .update({ guardianUids: ["m4parent"] });
    const key = await service.emit(
        service.event(trip, "trip_ended"),
        "ambiguous",
      ),
      eventPath = `${base}/notificationEvents/${key}`;
    await service.prepare(eventPath);
    const d = (await db.collection(`${eventPath}/deliveries`).get()).docs[0];
    let calls = 0;
    const sender = async () => {
      calls++;
      throw Error("Connection closed after submission");
    };
    await service.send(d.ref.path, sender, false);
    await service.send(d.ref.path, sender, false);
    assert.equal(calls, 1);
    assert.equal((await d.ref.get()).data().status, "dead");
    assert.equal((await d.ref.get()).data().failed, 1);
    assert.ok((await db.collection("notificationDeadLetters").get()).size > 0);
  },
);
test(
  "emulator: delayed consumer catches fresh geofence crossings from ordered history",
  { skip: !enabled },
  async () => {
    const t = { ...trip, tripId: "catchup" };
    await db.doc(`${base}/trips/catchup`).set(t);
    await db
      .doc(`${base}/trips/catchup/attendance/a`)
      .set({ studentId: "a", stopId: "s" });
    const points = Object.fromEntries(
      [13.002, 13.0018, 13.0001, 13.01].map((lat, i) => [
        `${i + 1}`,
        { lat, lng: 77, seq: i + 1, capturedAt: Date.now() },
      ]),
    );
    await rt
      .ref("liveTrips/notifyTenant/catchup")
      .set({
        access: { status: "active", branchId: "main" },
        position: points["4"],
        points,
      });
    await service.position("notifyTenant", "catchup");
    await service.position("notifyTenant", "catchup");
    const rows = (
      await db
        .collection(`${base}/notificationEvents`)
        .where("tripId", "==", "catchup")
        .get()
    ).docs.map((d) => d.data().type);
    assert.deepEqual(
      rows.sort(),
      ["trip_started", "bus_approaching", "bus_arrived"].sort(),
    );
  },
);
