const { test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const { seedOperations } = require("../scripts/seed-operations.cjs");
const {
  aggregate,
  reportRows,
  csv,
  pdf,
  ReportService,
  emulatorSignature,
  validEmulatorSignature,
} = require("../lib/operations/reports");
const {
  LifecycleService,
  expiryOffsets,
} = require("../lib/operations/lifecycle");
const {
  AdminOperations,
  assignmentConflicts,
} = require("../lib/operations/admin");
const { activeScope } = require("../lib/operations/common");
const { TransportService } = require("../lib/transport");
const { initializeApp, deleteApp } = require("firebase/app");
const {
  getFirestore,
  connectFirestoreEmulator,
  doc,
  getDoc,
  setDoc,
  collection,
  query,
  where,
  documentId,
  getDocs,
} = require("firebase/firestore");
const {
  getDatabase,
  connectDatabaseEmulator,
  ref,
  get,
  set,
} = require("firebase/database");
const {
  getStorage,
  connectStorageEmulator,
  ref: storageRef,
  uploadBytes,
  getBytes,
} = require("firebase/storage");
const { assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const base = "tenants/tenantA/branches/branchA",
  scope = {
    uid: "adminA",
    tenantId: "tenantA",
    branchId: "branchA",
    role: "transport_admin",
  };
let state, ops, life, reports;
const apps = [];
function client(uid, role, branchId = "branchA") {
  const app = initializeApp(
    {
      projectId: "demo-stopiq",
      apiKey: "fake",
      appId: `m5-${apps.length}`,
      databaseURL: "http://127.0.0.1:9000?ns=demo-stopiq-default-rtdb",
      storageBucket: "demo-stopiq.appspot.com",
    },
    `m5-${apps.length}`,
  );
  apps.push(app);
  const claims = { sub: uid, tenantId: "tenantA", branchId, role },
    db = getFirestore(app, "transport"),
    rt = getDatabase(app),
    storage = getStorage(app);
  connectFirestoreEmulator(db, "127.0.0.1", 8080, { mockUserToken: claims });
  connectDatabaseEmulator(rt, "127.0.0.1", 9000, { mockUserToken: claims });
  connectStorageEmulator(storage, "127.0.0.1", 9199, { mockUserToken: claims });
  return { db, rt, storage };
}
before(async () => {
  state = await seedOperations();
  ops = new AdminOperations(state.db, state.rt);
  life = new LifecycleService(state.db, state.rt);
  reports = new ReportService(state.db, state.rt);
});
after(async () => {
  await Promise.all(apps.map(deleteApp));
  await state.db.recursiveDelete(state.db.doc("tenants/tenantA"));
  await state.db.recursiveDelete(state.db.doc("_erpFixtures/tenantA_branchA"));
  await state.db.recursiveDelete(state.db.doc("_erpFixtures/tenantA_branchB"));
  for (const c of ["driverAccess", "guardianAccess"])
    await state.db.recursiveDelete(state.db.collection(c));
  await state.app.delete();
});
test("M5 month fixture aggregates exactly 90 trips and 1200 boarding records", async () => {
  const facts = [];
  for (const branch of ["branchA", "branchB"])
    facts.push(
      ...(
        await state.db
          .collection(`tenants/tenantA/branches/${branch}/reportFacts`)
          .get()
      ).docs.map((d) => d.data()),
    );
  const a = aggregate(facts);
  assert.equal(a.trips, 90);
  assert.equal(a.distanceMeters, 450000);
  assert.equal(a.durationSeconds, 172800);
  assert.equal(a.boarded, 1200);
  assert.equal(a.dropped, 1200);
  assert.equal(a.utilisation["driver:driver1"].trips, 30);
  assert.equal(reportRows("attendance", facts).length, 1200);
  assert.equal(
    reportRows("student_history", facts, "erp_student_1_1").length,
    30,
  );
  assert.equal(reportRows("punctuality", facts).length, 90);
  assert.equal(facts[0].lateDepartureMinutes, 5);
  assert.equal(facts[0].stops[0].delayMinutes, 2);
  const date = state.fixture.from;
  const daily = await reports.daily(base, date);
  assert.equal(daily.trips, 2);
  assert.equal(daily.boarded, 26);
  assert.deepEqual(await reports.daily(base, date), daily);
});
test("M5 CSV escapes formulas and quotes; Kannada PDF embeds font; signed capabilities expire", async () => {
  assert.match(csv([{ name: "=SUM(A1)", note: 'a,"b"' }]), /"'=SUM\(A1\)"/);
  assert.match(csv([{ name: 'a"b' }]), /a""b/);
  const result = await pdf([{ name: "ರವಿ", distanceMeters: 1000 }], "ಸಾರಿಗೆ ವರದಿ");
  assert.equal(result.subarray(0, 4).toString(), "%PDF");
  assert.ok(result.includes(Buffer.from("/FontFile2")));
  const path = `${base}/reports/file.csv`,
    now = Date.now(),
    expires = now + 60000,
    sig = emulatorSignature(path, expires);
  assert.ok(validEmulatorSignature(path, expires, sig, now));
  assert.ok(!validEmulatorSignature(path, expires, sig, expires));
  assert.ok(!validEmulatorSignature(path + "x", expires, sig, now));
  const report = await reports.generate(scope, {
    kind: "attendance",
    from: state.fixture.from,
    to: state.fixture.to,
    branchId: "branchA",
    format: "csv",
  });
  assert.equal(report.rows, 780);
  assert.match(report.downloadUrl, /downloadEmulatorReport/);
  await assert.rejects(
    reports.generate(scope, {
      kind: "attendance",
      from: state.fixture.from,
      to: state.fixture.to,
      branchId: "branchB",
      format: "csv",
    }),
    /branch/,
  );
});
test("M5 retention previews then compacts before deletion, retries safely, preserves active GPS", async () => {
  const preview = await life.retain(base);
  assert.equal(preview.removed, 0);
  assert.equal(preview.eligible, 1);
  assert.ok(
    (
      await state.rt.ref("liveTrips/tenantA/retention_old/points").get()
    ).exists(),
  );
  const result = await life.retain(base, false);
  assert.equal(result.removed, 1);
  const trip = (await state.db.doc(`${base}/trips/retention_old`).get()).data();
  assert.equal(trip.compactedPolyline.length, 2);
  assert.equal(
    (
      await state.rt.ref("liveTrips/tenantA/retention_old/points").get()
    ).exists(),
    false,
  );
  assert.equal((await life.retain(base, false)).removed, 0);
  await life.retain("tenants/tenantA/branches/branchB", false);
  assert.ok(
    (
      await state.rt.ref("liveTrips/tenantA/stale_demo/position").get()
    ).exists(),
  );
  // Crash after geometry persisted and raw points removed must keep that geometry.
  await state.db
    .doc(`${base}/trips/retention_old`)
    .update({ rawGpsCompactedAt: null, compactionPending: true });
  await life.retain(base, false);
  assert.deepEqual(
    (await state.db.doc(`${base}/trips/retention_old`).get()).data()
      .compactedPolyline,
    trip.compactedPolyline,
  );
});
test("M5 30/7-day expiry reminders are admin-only and deterministic", async () => {
  const now = Date.parse("2026-11-30T10:00:00Z");
  assert.equal(expiryOffsets("2026-12-30", now), 30);
  assert.equal(expiryOffsets("2026-12-07", now), 7);
  assert.equal(expiryOffsets("2026-12-08", now), null);
  // India has entered 1 December while UTC is still 30 November.
  assert.equal(
    expiryOffsets("2026-12-31", Date.parse("2026-11-30T19:00:00Z")),
    30,
  );
  assert.equal(
    expiryOffsets("2026-12-08", Date.parse("2026-11-30T19:00:00Z")),
    7,
  );
  await life.expiry(base);
  const before = (
    await state.db
      .collection(`${base}/notificationEvents`)
      .where("type", "==", "document_expiring")
      .get()
  ).docs;
  assert.equal(before.length, 6);
  assert.ok(before.every((d) => d.data().adminOnly));
  await life.expiry(base);
  assert.equal(
    (
      await state.db
        .collection(`${base}/notificationEvents`)
        .where("type", "==", "document_expiring")
        .get()
    ).size,
    before.length,
  );
});
test("M5 bulk assignment checks capacity, stops, cross-route conflicts and retries ERP links once", async () => {
  const rows = [
      { studentId: "a", routeId: "r" },
      { studentId: "b", routeId: "x" },
    ],
    route = { routeId: "r", stops: [{ stopId: "s" }] };
  assert.deepEqual(
    assignmentConflicts(
      rows,
      route,
      { capacity: 1 },
      { studentIds: ["b"], pickupStopId: "s", dropStopId: "s", move: false },
    ),
    ["two_routes", "over_capacity"],
  );
  assert.ok(
    assignmentConflicts(
      rows,
      route,
      { capacity: 5 },
      {
        studentIds: ["missing"],
        pickupStopId: "bad",
        dropStopId: "s",
        move: true,
      },
    ).includes("no_stop"),
  );
  const input = {
    commandId: "m5_assign",
    studentIds: ["unassigned"],
    routeId: "route1",
    pickupStopId: "stop1",
    dropStopId: "stop1",
    move: false,
  };
  assert.deepEqual(
    (await ops.assign(scope, { ...input, preview: true })).conflicts,
    [],
  );
  await ops.assign(scope, { ...input, preview: false });
  const fixture = state.db.doc(
      "_erpFixtures/tenantA_branchA/students/unassigned",
    ),
    revision = (await fixture.get()).data().revision;
  await ops.assign(scope, { ...input, preview: false });
  assert.equal((await fixture.get()).data().revision, revision);
  assert.equal(
    (await state.db.doc(`${base}/students/unassigned`).get()).data().routeId,
    "route1",
  );
  await assert.rejects(
    ops.assign(scope, {
      ...input,
      commandId: "m5_capacity",
      routeId: "route2",
      pickupStopId: "stop2",
      dropStopId: "stop2",
      move: true,
      preview: false,
    }),
    /over_capacity/,
  );
  await state.db
    .doc(`${base}/operationLocks/assignment`)
    .set({ commandId: "other" });
  await assert.rejects(
    ops.assign(scope, { ...input, commandId: "m5_locked", preview: false }),
    /Another assignment/,
  );
  await assert.rejects(
    new TransportService(state.db, state.rt).start(
      { ...scope, uid: "driver1", role: "driver" },
      { busId: "bus1", type: "pickup", commandId: "locked_start" },
    ),
    /assignment/i,
  );
  await state.db.doc(`${base}/operationLocks/assignment`).delete();
});
test("M5 rules keep new collections and Storage scoped, including active-only parent location", async () => {
  const admin = client("adminA", "transport_admin"),
    parent = client("parent1", "parent"),
    driver = client("driver1", "driver"),
    other = client("adminB", "transport_admin", "branchB");
  for (const collection of [
    "drivers",
    "reportFacts",
    "reportDays",
    "reportExports",
    "audit",
    "incidents",
  ]) {
    const path = `${base}/${collection}/ruleFixture`;
    await state.db.doc(path).set({ tenantId: "tenantA", branchId: "branchA" });
    await assertSucceeds(getDoc(doc(admin.db, path)));
    for (const c of [parent, driver, other])
      await assertFails(getDoc(doc(c.db, path)));
    await assertFails(setDoc(doc(admin.db, path), {}));
  }
  const path = `${base}/vehicleDocuments/bus1/test.pdf`;
  await assertSucceeds(
    uploadBytes(storageRef(admin.storage, path), Buffer.from("%PDF fixture"), {
      contentType: "application/pdf",
    }),
  );
  await assertSucceeds(getBytes(storageRef(admin.storage, path)));
  await assertFails(getBytes(storageRef(parent.storage, path)));
  await assertFails(
    uploadBytes(storageRef(other.storage, path), Buffer.from("bad"), {
      contentType: "application/pdf",
    }),
  );
  await assertFails(
    uploadBytes(storageRef(admin.storage, path + "x"), Buffer.from("bad"), {
      contentType: "text/javascript",
    }),
  );
  const live = "liveTrips/tenantA/m5_rules";
  await state.rt.ref(live).set({
    access: {
      branchId: "branchA",
      driverId: "driver1",
      status: "active",
      expiresAt: Date.now() + 60000,
      guardians: { parent1: true },
    },
    position: { lat: 13, lng: 77 },
  });
  await assertSucceeds(get(ref(parent.rt, live + "/position")));
  await state.rt.ref(live + "/access/status").set("completed");
  await assertFails(get(ref(parent.rt, live + "/position")));
});
test("M5 driver deactivation revokes cached JWT access, tokens and claims and is retryable", async () => {
  const c = client("driver2", "driver");
  await state.db
    .doc(`${base}/users/driver2/devices/phone`)
    .set({ token: "demo" });
  await assertSucceeds(getDoc(doc(c.db, `${base}/buses/bus2`)));
  await state.db.doc(`${base}/buses/bus2`).update({ capacity: 50 });
  const trip = await new TransportService(state.db, state.rt).start(
    { ...scope, uid: "driver2", role: "driver" },
    { busId: "bus2", type: "pickup", commandId: "before_deactivation" },
  );
  await ops.deactivate(scope, "driver2");
  assert.equal(
    (await state.db.doc(`${base}/trips/${trip.tripId}`).get()).data().status,
    "completed",
  );
  await ops.deactivate(scope, "driver2");
  assert.equal(
    (await state.auth.getUser("driver2")).customClaims.role,
    undefined,
  );
  assert.equal(
    (await state.db.collection(`${base}/users/driver2/devices`).get()).size,
    0,
  );
  await assertFails(getDoc(doc(c.db, `${base}/buses/bus2`)));
  const live = "liveTrips/tenantA/denied_driver";
  await state.rt.ref(live).set({
    access: {
      branchId: "branchA",
      driverId: "driver2",
      status: "active",
      expiresAt: Date.now() + 60000,
    },
    position: { lat: 13, lng: 77 },
  });
  await assertFails(get(ref(c.rt, live + "/position")));
  await assertFails(set(ref(c.rt, live + "/position"), {}));
  await assert.rejects(
    activeScope({ uid: "driver2", token: { ...scope, role: "driver" } }),
    /revoked/,
  );
  await assert.rejects(
    new TransportService(state.db, state.rt).start(
      { ...scope, uid: "driver2", role: "driver" },
      { busId: "bus2", type: "pickup", commandId: "revoked" },
    ),
    /revoked/,
  );
});
test("M5 SOS workflow records immutable notes, dedupes retry and prevents reopening resolved", async () => {
  const s = { ...scope, branchId: "branchB" },
    input = {
      eventKey: "sos_demo",
      commandId: "ack",
      status: "acknowledged",
      note: "Called office",
    };
  await ops.incident(s, input);
  await ops.incident(s, input);
  assert.equal(
    (
      await state.db
        .collection(
          "tenants/tenantA/branches/branchB/incidents/sos_demo/timeline",
        )
        .get()
    ).size,
    1,
  );
  await ops.incident(s, {
    ...input,
    commandId: "resolve",
    status: "resolved",
    note: "Vehicle inspected",
  });
  await assert.rejects(
    ops.incident(s, { ...input, commandId: "reopen" }),
    /resolved/,
  );
});
test("M5 privacy request is scoped, retryable and suppression prevents ERP resurrection", async () => {
  const input = {
    studentId: "unassigned",
    requestId: "privacy_fixture",
    action: "anonymise",
    confirm: true,
  };
  await assert.rejects(
    life.privacy(scope, { ...input, guardianUid: "parent2" }),
    /linked/,
  );
  assert.equal(
    (await state.db.doc(`${base}/students/unassigned`).get()).data()
      .privacySuppressed,
    undefined,
  );
  await life.privacy(scope, input);
  await life.privacy(scope, input);
  const { ErpSyncService } = require("../lib/erp/sync"),
    { EmulatorErpGateway } = require("../lib/erp/gateway");
  await new ErpSyncService(
    state.db,
    state.rt,
    new EmulatorErpGateway(state.db),
  ).reconcile({ tenantId: "tenantA", branchId: "branchA" }, "privacy_retry");
  const child = (
    await state.db.doc(`${base}/students/unassigned`).get()
  ).data();
  assert.ok(child.privacySuppressed);
  assert.deepEqual(child.guardianUids, []);
  assert.match(child.displayName, /^erased_/);
  await assert.rejects(
    life.privacy(scope, { ...input, studentId: "erp_student_1_1" }),
    /reused/,
  );
});

test("M5 route validation rejects unavailable drivers, duplicate PM stops and assignment races", async () => {
  const route = (await state.db.doc(`${base}/routes/route1`).get()).data();
  const input = {
    routeId: "route1",
    name: route.name,
    busId: "bus1",
    driverId: "missing",
    stops: route.stops,
    pmStops: route.stops,
    polyline: route.polyline,
    amDeparture: "08:00",
    pmDeparture: "16:00",
  };
  await assert.rejects(ops.route(scope, input), /unavailable/);
  const stops = [
    ...route.stops,
    { ...route.stops[0], stopId: "another", sequence: 2 },
  ];
  await assert.rejects(
    ops.route(scope, {
      ...input,
      driverId: "driver1",
      stops,
      pmStops: [route.stops[0], route.stops[0]],
    }),
    /stop sets/,
  );
  await state.db
    .doc(`${base}/operationLocks/assignment`)
    .set({ commandId: "pending_assignment" });
  await assert.rejects(
    ops.route(scope, { ...input, driverId: "driver1" }),
    /Assignment in progress/,
  );
  await state.db.doc(`${base}/operationLocks/assignment`).delete();
});

test("M5 guardian privacy export uses unique capabilities and deletion revokes cached access", async () => {
  const uid = "privacyGuardian",
    studentId = "privacyChild";
  await state.auth.createUser({ uid });
  await state.auth.setCustomUserClaims(uid, {
    tenantId: "tenantA",
    branchId: "branchA",
    role: "parent",
    erpRole: "guardian",
  });
  await state.db
    .doc(`${base}/users/${uid}`)
    .set({ uid, name: "Private guardian" });
  await state.db
    .doc(`${base}/users/${uid}/devices/phone`)
    .set({ token: "private-token", platform: "android" });
  await state.db.doc(`${base}/students/${studentId}`).set({
    studentId,
    tenantId: "tenantA",
    branchId: "branchA",
    guardianUids: [uid],
    displayName: "Private student",
    name: "Private student",
    busId: "bus1",
    routeId: "route1",
  });
  const parent = client(uid, "parent");
  await assertSucceeds(getDoc(doc(parent.db, `${base}/students/${studentId}`)));
  const request = {
    studentId,
    guardianUid: uid,
    requestId: "guardian_request",
    action: "export",
  };
  const first = await life.privacy(scope, request),
    second = await life.privacy(scope, request);
  assert.notEqual(first.storagePath, second.storagePath);
  const bucket = require("firebase-admin/storage")
    .getStorage()
    .bucket("demo-stopiq.appspot.com");
  const exported = JSON.parse(
    (await bucket.file(first.storagePath).download())[0].toString(),
  );
  assert.equal(exported.student.displayName, "Private student");
  assert.equal(exported.guardians[0].devices[0].platform, "android");
  const live = "liveTrips/tenantA/guardian_cached";
  await state.rt.ref(live).set({
    access: {
      branchId: "branchA",
      driverId: "driver1",
      status: "active",
      expiresAt: Date.now() + 60000,
      guardians: { [uid]: true },
    },
    position: { lat: 13, lng: 77 },
  });
  await assertSucceeds(get(ref(parent.rt, live + "/position")));
  await life.privacy(scope, { ...request, action: "anonymise", confirm: true });
  await life.privacy(scope, { ...request, action: "anonymise", confirm: true });
  await assertFails(getDoc(doc(parent.db, `${base}/students/${studentId}`)));
  await assertFails(get(ref(parent.rt, live + "/position")));
  assert.deepEqual((await state.auth.getUser(uid)).customClaims, {
    erpRole: "guardian",
  });
  assert.equal(
    (await state.db.collection(`${base}/users/${uid}/devices`).get()).size,
    0,
  );
  assert.equal((await bucket.file(first.storagePath).exists())[0], false);
  await assert.rejects(
    activeScope({
      uid,
      token: { tenantId: "tenantA", branchId: "branchA", role: "parent" },
    }),
    /revoked/,
  );
});

test("M5 PM trip freezes PM stop order, schedule, reversed path and ERP photo snapshot", async () => {
  const route = (await state.db.doc(`${base}/routes/route1`).get()).data(),
    a = route.stops[0],
    b = { ...a, stopId: "pm_second", name: "Second", sequence: 2 };
  await ops.route(scope, {
    routeId: "route1",
    name: route.name,
    busId: "bus1",
    driverId: "driver1",
    stops: [a, b],
    pmStops: [
      { ...b, sequence: 1, scheduledTime: "16:00" },
      { ...a, sequence: 2, scheduledTime: "16:10" },
    ],
    polyline: route.polyline,
    amDeparture: "08:00",
    pmDeparture: "16:00",
  });
  await state.db
    .doc(`${base}/students/erp_student_1_1`)
    .update({ photoUrl: "https://erp.example.test/photos/1" });
  const service = new TransportService(state.db, state.rt),
    driver = { ...scope, uid: "driver1", role: "driver" },
    started = await service.start(driver, {
      busId: "bus1",
      type: "drop",
      commandId: "pm_snapshot",
    });
  const trip = (
    await state.db.doc(`${base}/trips/${started.tripId}`).get()
  ).data();
  assert.deepEqual(
    trip.stops.map((s) => s.stopId),
    ["pm_second", "stop1"],
  );
  assert.equal(trip.scheduledDeparture, "16:00");
  assert.deepEqual(trip.polyline, route.polyline.slice().reverse());
  assert.equal(
    (
      await state.db
        .doc(`${base}/trips/${started.tripId}/attendance/erp_student_1_1`)
        .get()
    ).data().photoUrl,
    "https://erp.example.test/photos/1",
  );
  await service.end(driver, started.tripId);
});

test("B4.4 membership-filtered missing resources return empty without broadening document access", async () => {
  const p = client("b44Parent", "parent");
  for (const collectionPath of [
    "buses",
    "routes",
    "trips",
    "trips/b44Trip/attendance",
  ]) {
    const path = `${base}/${collectionPath}`;
    await state.db
      .doc(`${path}/b44Own`)
      .set({ guardianUids: ["b44Parent"], driverId: "b44Driver" });
    await state.db
      .doc(`${path}/b44Other`)
      .set({ guardianUids: ["otherParent"], driverId: "otherDriver" });
    const result = await assertSucceeds(
      getDocs(
        query(
          collection(p.db, path),
          where("guardianUids", "array-contains", "b44Parent"),
        ),
      ),
    );
    assert.deepEqual(result.docs.map((entry) => entry.id), ["b44Own"]);
    assert.equal(result.docs.find((entry) => entry.id === "b44Missing"), undefined);
    await assertFails(getDoc(doc(p.db, `${path}/b44Other`)));
    await assertFails(getDoc(doc(p.db, `${path}/b44Missing`)));
    await assertFails(getDocs(collection(p.db, path)));
  }
});
