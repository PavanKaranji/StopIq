const { test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const { initializeApp, deleteApp } = require("firebase/app");
const {
  writeBatch,
  getFirestore,
  connectFirestoreEmulator,
  doc,
  getDoc,
  setDoc,
  updateDoc,
  collection,
  getDocs,
  query,
  where,
} = require("firebase/firestore");
const {
  getDatabase,
  connectDatabaseEmulator,
  ref,
  set,
  update,
  get,
  remove,
} = require("firebase/database");
const { assertFails, assertSucceeds } = require("@firebase/rules-unit-testing");
const { seed } = require("../scripts/seed.cjs");
const {
  TransportService,
  scopeFor,
  normalizeStops,
  nextAttendance,
  startSchema,
  attendanceSchema,
} = require("../lib/transport");
let admin,
  service,
  sequence = 0;
const apps = [];
const scope = (
  uid = "driver1",
  branchId = "branchA",
  role = "driver",
  tenantId = "tenantA",
) => ({ uid, tenantId, branchId, role });
const base = "tenants/tenantA/branches/branchA";
function client(uid, claims = {}, databaseId = "transport") {
  const app = initializeApp(
    {
      projectId: "demo-stopiq",
      apiKey: "fake",
      appId: `test-${sequence++}`,
      databaseURL: "http://127.0.0.1:9000?ns=demo-stopiq-default-rtdb",
    },
    `test-${sequence}`,
  );
  apps.push(app);
  const db = getFirestore(app, databaseId),
    rt = getDatabase(app);
  const options = uid ? { mockUserToken: { sub: uid, ...claims } } : undefined;
  connectFirestoreEmulator(db, "127.0.0.1", 8080, options);
  connectDatabaseEmulator(rt, "127.0.0.1", 9000, options);
  return { db, rt };
}
const claims = (
  role = "parent",
  branchId = "branchA",
  tenantId = "tenantA",
) => ({ role, branchId, tenantId });
before(async () => {
  admin = await seed();
  service = new TransportService(admin.db, admin.rt);
});
after(async () => {
  await Promise.all(apps.map(deleteApp));
  await admin.app.delete();
});

test("claims fail closed for anonymous, legacy, invalid scope and wrong role", () => {
  for (const auth of [
    undefined,
    { uid: "x", token: { role: "transportAdmin", schoolId: "schoolA" } },
    { uid: "x", token: claims("parent", "../x") },
    { uid: "x", token: claims("parent") },
  ])
    assert.throws(() => scopeFor(auth, "driver"));
  assert.equal(
    scopeFor(
      { uid: "d", token: { ...claims("driver"), erpRole: "teacher" } },
      "driver",
    ).tenantId,
    "tenantA",
  );
  assert.throws(() =>
    startSchema.parse({
      busId: "bus1",
      type: "pickup",
      commandId: "x",
      tenantId: "forged",
    }),
  );
  assert.throws(() =>
    attendanceSchema.parse({
      tripId: "x",
      stopId: "s",
      studentIds: ["s"],
      status: "forged",
      bulk: true,
      commandId: "x",
    }),
  );
});
test("stop promotion preserves/generates IDs, time, sequence and rejects bad geometry", () => {
  const stops = normalizeStops(
    [
      { name: "Recorded", lat: 13, lng: 77 },
      {
        stopId: "stable",
        name: "Existing",
        lat: 13,
        lng: 77,
        scheduledTime: "09:30",
      },
    ],
    "submission1",
  );
  assert.equal(stops[0].stopId, "submission1_stop_1");
  assert.equal(stops[0].scheduledTime, "08:00");
  assert.equal(stops[1].stopId, "stable");
  assert.equal(stops[1].sequence, 2);
  assert.throws(() =>
    normalizeStops([{ name: "Bad", lat: 900, lng: 77 }], "s"),
  );
});
test("bulk attendance preserves absent/completed states and individual updates require expected state", () => {
  assert.equal(nextAttendance("absent", "boarded", "pickup", true), false);
  assert.equal(nextAttendance("deboarded", "boarded", "drop", true), false);
  assert.equal(nextAttendance("not_boarded", "deboarded", "drop", true), false);
  assert.equal(nextAttendance("boarded", "deboarded", "drop", true), true);
  assert.throws(() =>
    nextAttendance("boarded", "absent", "pickup", false, "not_boarded"),
  );
});
test("Firestore named database enforces own-child queries and tenant/branch boundaries", async () => {
  const parent = client("parent1", claims());
  await assertSucceeds(
    getDoc(doc(parent.db, `${base}/students/erp_student_1_1`)),
  );
  await assertFails(getDoc(doc(parent.db, `${base}/students/erp_student_2_1`)));
  await assertFails(getDocs(collection(parent.db, `${base}/students`)));
  assert.equal(
    (
      await assertSucceeds(
        getDocs(
          query(
            collection(parent.db, `${base}/students`),
            where("guardianUids", "array-contains", "parent1"),
          ),
        ),
      )
    ).size,
    13,
  );
  for (const c of [
    client(null),
    client("parent1", { role: "parent", schoolId: "schoolA" }),
    client("parent1", claims("parent", "branchB")),
    client("parent1", claims("parent", "branchA", "other")),
  ])
    await assertFails(getDoc(doc(c.db, `${base}/students/erp_student_1_1`)));
  for (const kind of [
    "buses/bus2",
    "routes/route2",
    "users/driver1",
    "driverInvites/anything",
  ])
    await assertFails(getDoc(doc(parent.db, `${base}/${kind}`)));
  await assertSucceeds(getDoc(doc(parent.db, `${base}/buses/bus1`)));
  await assertSucceeds(getDoc(doc(parent.db, `${base}/routes/route1`)));
  const driver = client("driver1", claims("driver"));
  await assertSucceeds(
    getDoc(doc(driver.db, `${base}/students/erp_student_1_1`)),
  );
  assert.equal(
    (
      await assertSucceeds(
        getDocs(
          query(
            collection(driver.db, `${base}/students`),
            where("busId", "==", "bus1"),
            where("driverId", "==", "driver1"),
          ),
        ),
      )
    ).size,
    13,
  );
  await assertFails(getDoc(doc(driver.db, `${base}/buses/bus2`)));
  await assertFails(
    updateDoc(doc(driver.db, `${base}/buses/bus1`), { driverId: "driver2" }),
  );
  const coordinator = client("adminA", claims("transport_admin"));
  await assertFails(
    updateDoc(doc(coordinator.db, `${base}/users/adminA`), { role: "parent" }),
  );
  await assertFails(
    setDoc(doc(coordinator.db, `${base}/students/new`), {
      tenantId: "tenantA",
      branchId: "branchA",
      guardianUids: ["parent1"],
    }),
  );
  await assertFails(
    getDoc(doc(coordinator.db, "tenants/tenantA/branches/branchB/buses/bus3")),
  );
  await assertFails(
    updateDoc(doc(coordinator.db, `${base}/buses/bus1`), {
      plateNumber: "DEMO-UPDATED",
    }),
  );
  await assertFails(
    updateDoc(doc(coordinator.db, `${base}/buses/bus1`), {
      tenantId: "forged",
    }),
  );
  await assertFails(
    updateDoc(doc(coordinator.db, `${base}/buses/bus1`), {
      guardianUids: ["intruder"],
    }),
  );
});
test("forged override ownership/status and submission scope are denied", async () => {
  const parent = client("parent1", claims());
  const valid = {
    tenantId: "tenantA",
    branchId: "branchA",
    parentId: "parent1",
    studentId: "erp_student_1_1",
    status: "pending",
    date: "2026-11-26",
    overrideStopId: "stop1",
  };
  await assertSucceeds(
    setDoc(doc(parent.db, `${base}/overrides/valid`), valid),
  );
  for (const change of [
    { parentId: "parent2" },
    { studentId: "erp_student_2_1" },
    { status: "approved" },
    { tenantId: "other" },
  ])
    await assertFails(
      setDoc(doc(parent.db, `${base}/overrides/forged`), {
        ...valid,
        ...change,
      }),
    );
  const driver = client("driver1", claims("driver"));
  const submission = {
    tenantId: "tenantA",
    branchId: "branchA",
    submissionId: "sub1",
    submittedBy: "driver1",
    status: "pending_approval",
  };
  await assertSucceeds(
    setDoc(doc(driver.db, `${base}/routeSubmissions/sub1`), submission),
  );
  await assertFails(
    setDoc(doc(driver.db, `${base}/routeSubmissions/sub2`), {
      ...submission,
      submissionId: "sub2",
      tenantId: "other",
    }),
  );
  await assertFails(
    updateDoc(doc(driver.db, `${base}/routeSubmissions/sub1`), {
      status: "approved",
    }),
  );
});
test("concurrent starts, active assignment, immutable attendance events, retries, end and fresh trip IDs", async () => {
  const s = scope();
  const starts = await Promise.all([
    service.start(s, { busId: "bus1", type: "pickup", commandId: "tripA" }),
    service.start(s, { busId: "bus1", type: "pickup", commandId: "tripB" }),
  ]);
  const tripId = starts[0].tripId;
  assert.equal(starts[1].tripId, tripId);
  await assert.rejects(
    service.start(scope("driver2"), {
      busId: "bus1",
      type: "pickup",
      commandId: "forged",
    }),
  );
  await assert.rejects(
    service.start(scope("driver1", "branchB"), {
      busId: "bus1",
      type: "pickup",
      commandId: "forged",
    }),
  );
  const parent = client("parent1", claims()),
    other = client("parent2", claims()),
    driver = client("driver1", claims("driver")),
    coordinator = client("adminA", claims("transport_admin"));
  await assertSucceeds(getDoc(doc(parent.db, `${base}/trips/${tripId}`)));
  await assertFails(getDoc(doc(other.db, `${base}/trips/${tripId}`)));
  for (const c of [driver, parent, coordinator])
    await assertFails(
      updateDoc(doc(c.db, `${base}/trips/${tripId}`), { status: "completed" }),
    );
  await assertFails(
    updateDoc(doc(coordinator.db, `${base}/buses/bus1`), {
      driverId: "driver2",
    }),
  );
  const input = {
    tripId,
    stopId: "stop1",
    studentIds: ["erp_student_1_1"],
    status: "absent",
    expectedStatus: "not_boarded",
    bulk: false,
    commandId: "absent1",
  };
  await service.attendance(s, input);
  await service.attendance(s, input);
  await service.attendance(s, {
    ...input,
    studentIds: ["erp_student_1_1", "erp_student_1_2"],
    status: "boarded",
    bulk: true,
    commandId: "bulk1",
  });
  assert.equal(
    (
      await assertSucceeds(
        getDocs(
          query(
            collection(driver.db, `${base}/trips/${tripId}/attendance`),
            where("driverId", "==", "driver1"),
          ),
        ),
      )
    ).size,
    13,
  );
  await assertFails(
    updateDoc(doc(coordinator.db, `${base}/routes/route1`), { stops: [] }),
  );
  const records = await admin.db
    .doc(`${base}/trips/${tripId}`)
    .collection("attendance")
    .get();
  assert.equal(
    records.docs.find((d) => d.id === "erp_student_1_1").data().status,
    "absent",
  );
  assert.equal(
    records.docs.find((d) => d.id === "erp_student_1_2").data().status,
    "boarded",
  );
  await assert.rejects(service.attendance(scope("driver2"), input));
  await assert.rejects(
    service.attendance(s, { ...input, studentIds: ["erp_student_2_1"] }),
  );
  await assertFails(
    updateDoc(
      doc(driver.db, `${base}/trips/${tripId}/attendance/erp_student_1_1`),
      { status: "boarded" },
    ),
  );
  await assertSucceeds(
    getDoc(
      doc(parent.db, `${base}/trips/${tripId}/attendance/erp_student_1_1`),
    ),
  );
  await assertFails(
    getDoc(doc(other.db, `${base}/trips/${tripId}/attendance/erp_student_1_1`)),
  );
  await service.attendance(s, {
    ...input,
    studentIds: ["erp_student_1_2"],
    status: "not_boarded",
    expectedStatus: "boarded",
    commandId: "reset1",
  });
  assert.equal(
    (
      await admin.db
        .doc(`${base}/trips/${tripId}/attendance/erp_student_1_2`)
        .get()
    ).data().boardedAt,
    null,
  );
  assert.equal(
    (await admin.db.doc(`${base}/trips/${tripId}`).collection("events").get())
      .size,
    3,
  );
  await assertFails(
    setDoc(doc(driver.db, `${base}/trips/${tripId}/events/forged`), {
      from: "not_boarded",
      to: "boarded",
    }),
  );
  await service.end(s, tripId);
  await service.end(s, tripId);
  assert.equal(
    (await admin.db.doc(`${base}/trips/${tripId}`).get()).data().status,
    "completed",
  );
  assert.equal(
    (
      await admin.rt.ref(`liveTrips/tenantA/${tripId}/access/status`).get()
    ).val(),
    "closed",
  );
  await assert.rejects(service.attendance(s, input));
  const fresh = await service.start(s, {
    busId: "bus1",
    type: "pickup",
    commandId: "tripFresh",
  });
  assert.notEqual(fresh.tripId, tripId);
  assert.equal(
    (
      await admin.db
        .doc(`${base}/trips/tripFresh/attendance/erp_student_1_1`)
        .get()
    ).data().status,
    "not_boarded",
  );
  await service.end(s, fresh.tripId);
});
test("RTDB grants deny wrong drivers/parents/scopes, tampering, stale timestamps and closed trips", async () => {
  const started = await service.start(scope(), {
    busId: "bus1",
    type: "drop",
    commandId: "tripRtdb",
  });
  const tripId = started.tripId;
  const driver = client("driver1", claims("driver")),
    parent = client("parent1", claims());
  const path = `liveTrips/tenantA/${tripId}/position`;
  const position = {
    pointId: "rule_point_1",
    seq: 1,
    capturedAt: Date.now(),
    accuracy: 5,
    tenantId: "tenantA",
    branchId: "branchA",
    tripId,
    lat: 13,
    lng: 77,
    speed: 0,
    heading: 0,
    ts: Date.now(),
    status: "en_route",
  };
  await assertSucceeds(
    update(ref(driver.rt, `liveTrips/tenantA/${tripId}`), {
      position,
      "points/rule_point_1": position,
    }),
  );
  await assertSucceeds(get(ref(parent.rt, path)));
  for (const c of [
    client("driver2", claims("driver")),
    client("parent2", claims()),
    client("driver1", claims("driver", "branchB")),
    client(null),
  ]) {
    await assertFails(get(ref(c.rt, path)));
    await assertFails(set(ref(c.rt, path), position));
  }
  await assertFails(set(ref(parent.rt, path), position));
  await assertFails(
    set(ref(driver.rt, `liveTrips/tenantA/${tripId}/access`), {
      driverId: "driver1",
      status: "active",
    }),
  );
  for (const change of [
    { lat: 100 },
    { ts: 0 },
    { extra: "bad" },
    { branchId: "other" },
    { status: "offline" },
  ])
    await assertFails(set(ref(driver.rt, path), { ...position, ...change }));
  await assertFails(remove(ref(driver.rt, path)));
  await service.end(scope(), tripId);
  await assertFails(set(ref(driver.rt, path), { ...position, ts: Date.now() }));
  await assertFails(get(ref(parent.rt, path)));
});
test("review and date-specific overrides preserve student masters", async () => {
  const s = scope("adminA", "branchA", "transport_admin"),
    branch = admin.db.doc(base);
  await branch
    .collection("routeSubmissions")
    .doc("review1")
    .set({
      status: "pending_approval",
      routeName: "Recorded",
      submittedBy: "driver1",
      rawPolyline: [{ lat: 13, lng: 77, timestamp: "ignored" }],
    });
  await service.review(s, {
    submissionId: "review1",
    status: "approved",
    stops: [{ name: "Depot", lat: 13, lng: 77 }],
  });
  const route = (
    await branch.collection("routes").doc("route_review1").get()
  ).data();
  assert.equal(route.stops[0].stopId, "review1_stop_1");
  assert.equal(route.stops[0].scheduledTime, "08:00");
  await assert.rejects(
    service.review(scope(), {
      submissionId: "review1",
      status: "approved",
      stops: [],
    }),
  );
  const old = (
    await branch.collection("students").doc("erp_student_1_1").get()
  ).data();
  await service.resolveOverride(s, { overrideId: "valid", status: "approved" });
  assert.deepEqual(
    (await branch.collection("students").doc("erp_student_1_1").get()).data(),
    old,
  );
});
test("interrupted starts and ends recover without duplicate trips or resurrected grants", async () => {
  const failedRealtime = {
    ref() {
      throw Error("Simulated RTDB outage");
    },
  };
  const interrupted = new TransportService(admin.db, failedRealtime);
  const s = scope("driver2");
  await assert.rejects(
    interrupted.start(s, {
      busId: "bus2",
      type: "pickup",
      commandId: "recoverStart",
    }),
  );
  assert.equal(
    (await admin.db.doc(`${base}/trips/recoverStart`).get()).data().status,
    "starting",
  );
  const recovered = await service.start(s, {
    busId: "bus2",
    type: "pickup",
    commandId: "retryWithNewClientId",
  });
  assert.equal(recovered.tripId, "recoverStart");
  await assert.rejects(interrupted.end(s, recovered.tripId));
  assert.equal(
    (await admin.db.doc(`${base}/trips/recoverStart`).get()).data().status,
    "closing",
  );
  await assert.rejects(
    service.attendance(s, {
      tripId: recovered.tripId,
      stopId: "stop2",
      studentIds: ["erp_student_2_1"],
      status: "boarded",
      bulk: true,
      commandId: "duringClose",
    }),
  );
  await service.end(s, recovered.tripId);
  await assert.rejects(
    service.start(s, {
      busId: "bus2",
      type: "pickup",
      commandId: "recoverStart",
    }),
  );
  assert.equal(
    (
      await admin.rt.ref("liveTrips/tenantA/recoverStart/access/status").get()
    ).val(),
    "closed",
  );
});
test("legacy global collections and forged named database paths fail closed", async () => {
  const adminClient = client("adminA", claims("transport_admin"));
  for (const path of [
    "schools/schoolA/buses/bus1",
    "users/adminA",
    "tripAttendance/bus1/trips/legacy",
    "routeSubmissions/legacy",
  ]) {
    await assertFails(getDoc(doc(adminClient.db, path)));
    await assertFails(
      setDoc(doc(adminClient.db, path), { role: "transport_admin" }),
    );
  }
});
test("migration requires verified ERP identities, rejects active telemetry, and retains scope", () => {
  const { transform } = require("../scripts/migrate.cjs");
  const input = {
    tenantId: "tenantA",
    branchId: "branchA",
    schoolId: "schoolA",
    studentMap: {},
    records: [
      {
        path: "schools/schoolA/students/local",
        data: { name: "Child", busId: "bus1" },
      },
    ],
  };
  assert.throws(() => transform(input), /mapping missing/);
  input.studentMap.local = {
    studentId: "erp1",
    guardianUids: ["parent1"],
    driverId: "driver1",
    routeId: "route1",
  };
  const result = transform(input);
  assert.equal(result[0].path, `${base}/students/erp1`);
  assert.equal(result[0].data.tenantId, "tenantA");
  assert.throws(
    () =>
      transform({
        ...input,
        records: [
          { path: "schools/schoolA/buses/bus1", data: { status: "en_route" } },
        ],
      }),
    /End all trips/,
  );
  assert.throws(
    () =>
      transform({
        ...input,
        records: [{ path: "schools/other/students/local", data: {} }],
      }),
    /Unexpected source/,
  );
});
test("route simplification retains shape and canonical endpoints", () => {
  const { simplifyPolyline } = require("../lib/geometry");
  const points = [
    { lat: 0, lng: 0 },
    { lat: 1, lng: 1 },
    { lat: 2, lng: 2 },
  ];
  assert.deepEqual(simplifyPolyline(points), [points[0], points[2]]);
  assert.equal(
    simplifyPolyline([
      { lat: 0, lng: 0 },
      { lat: 1, lng: 0 },
      { lat: 1, lng: 1 },
    ]).length,
    3,
  );
});
test("default database is denied in the isolated emulator configuration", async () => {
  const c = client("adminA", claims("transport_admin"), "(default)");
  await assertFails(
    setDoc(doc(c.db, `${base}/buses/bus1`), {
      tenantId: "tenantA",
      branchId: "branchA",
    }),
  );
  await assertFails(getDoc(doc(c.db, `${base}/students/erp_student_1_1`)));
});
test("exported callable handlers reject forged scope, wrong role and client claim provisioning", async () => {
  const functions = require("../lib/index");
  await assert.rejects(
    async () =>
      functions.setRoleAndSchool.run({
        data: { targetUid: "adminA", role: "transport_admin" },
        auth: { uid: "adminA", token: claims("transport_admin") },
      }),
    (e) => e.code === "permission-denied",
  );
  await assert.rejects(
    async () =>
      functions.startTrip.run({
        data: { busId: "bus1", type: "pickup", commandId: "noauth" },
      }),
    (e) => e.code === "unauthenticated",
  );
  await assert.rejects(
    async () =>
      functions.startTrip.run({
        data: { busId: "bus1", type: "pickup", commandId: "parent" },
        auth: { uid: "parent1", token: claims() },
      }),
    (e) => e.code === "permission-denied",
  );
  await assert.rejects(
    async () =>
      functions.startTrip.run({
        data: {
          busId: "bus1",
          type: "pickup",
          commandId: "spoof",
          tenantId: "other",
        },
        auth: { uid: "driver1", token: claims("driver") },
      }),
    (e) => e.code === "invalid-argument",
  );
  await assert.rejects(
    async () =>
      functions.reportTripDelay.run({
        data: { tripId: "tripA", delayMinutes: 5, message: "Delay" },
        auth: { uid: "driver2", token: claims("driver") },
      }),
    (e) => e.code === "permission-denied",
  );
});
test("approved stop override affects only the matching date trip snapshot", async () => {
  const branch = admin.db.doc(base),
    s = scope("driver2");
  const routeRef = branch.collection("routes").doc("route2"),
    route = (await routeRef.get()).data();
  await routeRef.update({
    stops: [
      ...route.stops,
      { ...route.stops[0], stopId: "alternate", sequence: 2 },
    ],
  });
  const date = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Kolkata",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date());
  await branch.collection("overrides").doc("dated").set({
    date,
    status: "approved",
    studentId: "erp_student_2_1",
    parentId: "parent2",
    overrideStopId: "alternate",
  });
  const first = await service.start(s, {
    busId: "bus2",
    type: "pickup",
    commandId: "overrideToday",
  });
  assert.equal(
    (
      await branch
        .collection("trips")
        .doc(first.tripId)
        .collection("attendance")
        .doc("erp_student_2_1")
        .get()
    ).data().stopId,
    "alternate",
  );
  await service.end(s, first.tripId);
  await branch
    .collection("overrides")
    .doc("dated")
    .update({ date: "2099-01-01" });
  const second = await service.start(s, {
    busId: "bus2",
    type: "pickup",
    commandId: "overrideOtherDate",
  });
  assert.equal(
    (
      await branch
        .collection("trips")
        .doc(second.tripId)
        .collection("attendance")
        .doc("erp_student_2_1")
        .get()
    ).data().stopId,
    "stop2",
  );
  await service.end(s, second.tripId);
  assert.equal(
    (await branch.collection("students").doc("erp_student_2_1").get()).data()
      .defaultStopId,
    "stop2",
  );
});

test("RTDB ETA throttles, duplicate triggers are idempotent and closed trips reject late triggers", async () => {
  const { calculateClockTime } = require("../lib/eta_helper");
  assert.equal(
    calculateClockTime(10, new Date("2026-11-26T18:25:00Z")),
    "00:05",
  );
  const { onBusLocationUpdate } = require("../lib/index");
  const { tripId } = await service.start(scope(), {
    busId: "bus1",
    type: "pickup",
    commandId: "tripEta",
  });
  const tripRef = admin.db.doc(`${base}/trips/${tripId}`),
    stop = (await tripRef.get()).data().stops[0];
  const root = admin.rt.ref(`liveTrips/tenantA/${tripId}`);
  const driver = client("driver1", claims("driver")),
    parent = client("parent1", claims()),
    other = client("parent2", claims());
  const point = {
    tenantId: "tenantA",
    branchId: "branchA",
    tripId,
    lat: stop.lat,
    lng: stop.lng,
    speed: 5,
    heading: 90,
    status: "en_route",
    ts: Date.now(),
    capturedAt: Date.now(),
    seq: 1,
    pointId: "000000000001",
    accuracy: 5,
  };
  const { update } = require("firebase/database");
  const payload = { position: point, [`points/${point.pointId}`]: point };
  await assertSucceeds(
    update(ref(driver.rt, `liveTrips/tenantA/${tripId}`), payload),
  );
  await assertFails(
    update(ref(other.rt, `liveTrips/tenantA/${tripId}`), payload),
  );
  await assertFails(
    set(ref(driver.rt, `liveTrips/tenantA/${tripId}/eta`), { forged: true }),
  );
  const event = {
    params: { tenantId: "tenantA", tripId },
    data: { after: await root.child("position").get() },
  };
  await Promise.all([
    onBusLocationUpdate.run(event),
    onBusLocationUpdate.run(event),
  ]);
  const eta = (await root.child("eta").get()).val();
  assert.equal(eta.positionSeq, 1);
  assert.equal((await root.child("metrics").get()).val().seq, 1);
  assert.equal((await tripRef.collection("geofenceEvents").get()).size, 0);
  await assertSucceeds(get(ref(parent.rt, `liveTrips/tenantA/${tripId}/eta`)));
  await assertFails(get(ref(other.rt, `liveTrips/tenantA/${tripId}/eta`)));
  await assertFails(get(ref(parent.rt, `liveTrips/tenantA/${tripId}/points`)));
  const second = {
    ...point,
    seq: 2,
    pointId: "000000000002",
    ts: Date.now(),
    capturedAt: Date.now(),
    lng: point.lng + 0.0001,
  };
  await assertSucceeds(
    update(ref(driver.rt, `liveTrips/tenantA/${tripId}`), {
      position: second,
      [`points/${second.pointId}`]: second,
    }),
  );
  await assertFails(
    update(ref(driver.rt, `liveTrips/tenantA/${tripId}`), payload),
  ); // cannot rewind history or marker
  await onBusLocationUpdate.run(event);
  assert.deepEqual((await root.child("eta").get()).val(), eta); // 10-second throttle
  await service.advanceStop(scope(), {
    tripId,
    stopId: stop.stopId,
    status: "skipped",
  });
  await service.advanceStop(scope(), {
    tripId,
    stopId: stop.stopId,
    status: "skipped",
  });
  await assert.rejects(
    service.advanceStop(scope("driver2"), {
      tripId,
      stopId: stop.stopId,
      status: "skipped",
    }),
  );
  await service.end(scope(), tripId);
  const completed = (await tripRef.get()).data();
  assert.equal(completed.summary.sampleCount, 2);
  await service.end(scope(), tripId);
  assert.deepEqual((await tripRef.get()).data(), completed);
  await onBusLocationUpdate.run(event);
  assert.deepEqual((await root.child("eta").get()).val(), eta);
  await assertFails(
    update(ref(driver.rt, `liveTrips/tenantA/${tripId}`), { position: second }),
  );
});

test("legacy wizard direct writes are denied; M5 uses validated callables", async () => {
  const coordinator = client("adminA", claims("transport_admin"));
  const bus = {
    tenantId: "tenantA",
    branchId: "branchA",
    schoolId: "branchA",
    busId: "wizardBus",
    plateNumber: "DEMO-WIZARD",
    capacity: 42,
    status: "offline",
  };
  const route = {
    tenantId: "tenantA",
    branchId: "branchA",
    routeId: "wizardRoute",
    busId: "wizardBus",
    name: "Wizard",
    stops: [],
    routeSetupStatus: "bus_added",
  };
  const denied = writeBatch(coordinator.db);
  denied.set(doc(coordinator.db, `${base}/buses/wizardBus`), bus);
  denied.set(doc(coordinator.db, `${base}/routes/wizardRoute`), {
    ...route,
    branchId: "",
  });
  await assertFails(denied.commit());
  assert.equal(
    (await admin.db.doc(`${base}/buses/wizardBus`).get()).exists,
    false,
  );
  const allowed = writeBatch(coordinator.db);
  allowed.set(doc(coordinator.db, `${base}/buses/wizardBus`), bus);
  allowed.set(doc(coordinator.db, `${base}/routes/wizardRoute`), route);
  await assertFails(allowed.commit());
  assert.equal(
    (await admin.db.doc(`${base}/buses/wizardBus`).get()).exists,
    false,
  );
});

// M2 integration regressions. All gateways and databases below are emulator-only.
const {
  EmulatorErpGateway,
  DataConnectErpGateway,
} = require("../lib/erp/gateway");
const { ErpSyncService, digest } = require("../lib/erp/sync");
const { LiveTripReader } = require("../lib/live_trip");
const erpScope = { tenantId: "tenantA", branchId: "branchB" };
const syncService = () =>
  new ErpSyncService(admin.db, admin.rt, new EmulatorErpGateway(admin.db));

test("M2 Data Connect gateway fails closed until configured and maps exact named operations", async () => {
  await assert.rejects(
    new DataConnectErpGateway().getBranch(erpScope),
    /not configured/,
  );
  const calls = [];
  const stub = new DataConnectErpGateway({
    async execute(name, variables) {
      calls.push({ name, variables });
      if (name === "StopIQGetBranch")
        return {
          branch: {
            ...erpScope,
            name: "Branch",
            academicYearId: "2026_27",
            revision: 1,
          },
        };
      if (name === "StopIQGetStudentsByBranch")
        return {
          students: [
            {
              ...erpScope,
              studentId: "s",
              displayName: "ERP Student",
              classId: "c",
              photoUrl: null,
              revision: 1,
              active: true,
            },
          ],
          studentTransports: [
            {
              studentId: "s",
              routeId: "r",
              pickupStopId: "p",
              dropStopId: "d",
              academicYearId: "2026_27",
              status: "active",
            },
          ],
        };
      if (name === "StopIQGetGuardiansForStudent")
        return { guardians: [{ uid: "g" }] };
      return { classes: [{ ...erpScope, classId: "c", name: "Class" }] };
    },
  });
  assert.equal(
    (await stub.getStudentsByBranch(erpScope)).students[0].transport.dropStopId,
    "d",
  );
  assert.deepEqual(await stub.getGuardiansForStudent(erpScope, "s"), ["g"]);
  assert.equal((await stub.getClassList(erpScope))[0].classId, "c");
  assert.deepEqual(
    calls.map((c) => c.name),
    [
      "StopIQGetBranch",
      "StopIQGetStudentsByBranch",
      "StopIQGetGuardiansForStudent",
      "StopIQGetClassList",
    ],
  );
  assert.equal(calls[1].variables.limit, 100);
  assert.equal(calls[1].variables.tenantId, "tenantA");
});

test("M2 sync is idempotent and source data never comes from client-writable snapshots", async () => {
  const snapshot = admin.db.doc(
    "tenants/tenantA/branches/branchB/students/erp_student_3_1",
  );
  const before = (await snapshot.get()).data();
  const first = await syncService().reconcile(erpScope, "m2-idempotent");
  const second = await syncService().reconcile(erpScope, "m2-idempotent");
  assert.equal(first.changed, 0);
  assert.equal(second.changed, 0);
  assert.equal(second.students, 14);
  assert.equal(
    (await snapshot.get()).data().syncedAt.toMillis(),
    before.syncedAt.toMillis(),
  );
  const parent = client("parent3", claims("parent", "branchB"));
  await assertFails(
    setDoc(
      doc(parent.db, "_erpFixtures/tenantA_branchB/students/erp_student_3_1"),
      { displayName: "Forged" },
    ),
  );
  await assertFails(getDoc(doc(parent.db, "erpSyncScopes/tenantA_branchB")));
});

test("M2 ERP event and nightly reconciliation read authoritative source and deduplicate replays", async () => {
  const source = admin.db.doc(
    "_erpFixtures/tenantA_branchB/students/erp_student_3_1",
  );
  await source.update({ displayName: "Changed in ERP", revision: 2 });
  await admin.db.doc("_erpFixtures/tenantA_branchB").update({ revision: 2 });
  // Legacy synthetic handler is intentionally not a deployed B1+ export.
  const { onErpTransportChange, reconcileErpNightly } = require("../lib/erp/triggers");
  const event = {
    id: "m2-pubsub",
    data: {
      message: {
        json: {
          ...erpScope,
          eventId: "m2-change",
          entity: "student",
          studentId: "erp_student_3_1",
        },
      },
    },
  };
  await onErpTransportChange.run(event);
  const target = admin.db.doc(
    "tenants/tenantA/branches/branchB/students/erp_student_3_1",
  );
  const before = (await target.get()).data();
  assert.equal(before.displayName, "Changed in ERP");
  assert.equal(before.class, "Class 1");
  await onErpTransportChange.run(event);
  assert.equal(
    (await target.get()).data().syncedAt.toMillis(),
    before.syncedAt.toMillis(),
  );
  await reconcileErpNightly.run({ scheduleTime: "2026-11-27T02:00:00+05:30" });
  assert.equal((await target.get()).data().syncHash, before.syncHash);
});

test("M2 sync revokes changed guardian reads on snapshots, trip attendance and live positions", async () => {
  const scopeA = { tenantId: "tenantA", branchId: "branchA" };
  const tripId = (
    await service.start(scope(), {
      busId: "bus1",
      type: "pickup",
      commandId: "m2Guardians",
    })
  ).tripId;
  const path = `liveTrips/tenantA/${tripId}/position`;
  await admin.rt.ref(path).set({
    tenantId: "tenantA",
    branchId: "branchA",
    tripId,
    lat: 13,
    lng: 77,
    speed: 0,
    heading: 0,
    ts: Date.now(),
    status: "en_route",
  });
  const oldParent = client("parent1", claims()),
    newParent = client("parent2", claims());
  await assertSucceeds(get(ref(oldParent.rt, path)));
  const guardians = admin.db.collection(
    "_erpFixtures/tenantA_branchA/guardians",
  );
  for (let i = 1; i <= 13; i++)
    await guardians
      .doc(`erp_student_1_${i}`)
      .set({ guardianUids: ["parent2"] });
  await admin.db.doc("_erpFixtures/tenantA_branchA").update({ revision: 2 });
  await syncService().reconcile(scopeA, "m2-guardian-change");
  await assertFails(
    getDoc(doc(oldParent.db, `${base}/students/erp_student_1_1`)),
  );
  await assertFails(
    getDoc(
      doc(oldParent.db, `${base}/trips/${tripId}/attendance/erp_student_1_1`),
    ),
  );
  assert.equal(
    (
      await admin.rt
        .ref(`liveTrips/tenantA/${tripId}/access/guardians/parent1`)
        .get()
    ).exists(),
    false,
  );
  // A fresh client proves server revocation; an already-read value may remain in SDK cache.
  await assertFails(get(ref(client("parent1", claims()).rt, path)));
  await assertSucceeds(get(ref(newParent.rt, path)));
  await assertSucceeds(
    getDoc(doc(newParent.db, `${base}/students/erp_student_1_1`)),
  );
  await service.end(scope(), tripId);
  for (let i = 1; i <= 13; i++)
    await guardians
      .doc(`erp_student_1_${i}`)
      .set({ guardianUids: ["parent1"] });
  await admin.db.doc("_erpFixtures/tenantA_branchA").update({ revision: 3 });
  await syncService().reconcile(scopeA, "m2-restore-guardians");
});

test("M2 failures create replayable dead letters without deleting snapshots; leases block racing starts", async () => {
  const eventId = "m2-source-failure",
    key = digest([erpScope.tenantId, erpScope.branchId]);
  const gateway = new EmulatorErpGateway(admin.db);
  gateway.getGuardiansForStudent = async () => {
    throw Error("ERP temporarily unavailable");
  };
  await assert.rejects(
    new ErpSyncService(admin.db, admin.rt, gateway).reconcile(
      erpScope,
      eventId,
    ),
  );
  const failure = admin.db.doc(`erpSyncFailures/${digest([key, eventId])}`);
  assert.equal((await failure.get()).data().status, "pending");
  assert.equal((await failure.get()).data().attempts, 1);
  assert.equal(
    (
      await admin.db
        .collection("tenants/tenantA/branches/branchB/students")
        .get()
    ).size,
    14,
  );
  await syncService().reconcile(erpScope, eventId);
  assert.equal((await failure.get()).data().status, "resolved");
  const lock = admin.db.doc(`erpSyncLeases/${key}`);
  await lock.set({ owner: "other", expiresAt: Date.now() + 60000 });
  await assert.rejects(
    service.start(scope("driver3", "branchB"), {
      busId: "bus3",
      type: "pickup",
      commandId: "m2Locked",
    }),
    /refresh/,
  );
  await assert.rejects(
    syncService().reconcile(erpScope, "m2-locked"),
    /ERP sync failed/,
  );
  await lock.delete();
});

test("M2 complete reconciliation tombstones removed students and restores current source on retry", async () => {
  const source = admin.db.doc(
      "_erpFixtures/tenantA_branchB/students/erp_student_3_14",
    ),
    original = (await source.get()).data();
  await source.delete();
  await admin.db.doc("_erpFixtures/tenantA_branchB").update({ revision: 3 });
  await syncService().reconcile(erpScope, "m2-delete");
  const target = admin.db.doc(
    "tenants/tenantA/branches/branchB/students/erp_student_3_14",
  );
  assert.equal((await target.get()).data().active, false);
  assert.deepEqual((await target.get()).data().guardianUids, []);
  await source.set(original);
  await admin.db.doc("_erpFixtures/tenantA_branchB").update({ revision: 4 });
  await syncService().reconcile(erpScope, "m2-restore");
  assert.equal((await target.get()).data().active, true);
});

test("M2 RTDB tenant admins, branch parents, expiry, named DB and Functions reader agree", async () => {
  const tripId = (
    await service.start(scope("driver3", "branchB"), {
      busId: "bus3",
      type: "pickup",
      commandId: "m2Rtdb",
    })
  ).tripId;
  const path = `liveTrips/tenantA/${tripId}/position`,
    driver = client("driver3", claims("driver", "branchB"));
  const point = {
    pointId: "reader_point_1",
    seq: 1,
    capturedAt: Date.now(),
    accuracy: 5,
    tenantId: "tenantA",
    branchId: "branchB",
    tripId,
    lat: 13,
    lng: 77,
    speed: 8.5,
    heading: 120,
    ts: Date.now(),
    status: "en_route",
  };
  await assertSucceeds(
    update(ref(driver.rt, `liveTrips/tenantA/${tripId}`), {
      position: point,
      "points/reader_point_1": point,
    }),
  );
  const reader = new LiveTripReader(admin.rt);
  assert.equal((await reader.readActive("tenantA", tripId)).speed, 8.5);
  await assertSucceeds(
    get(ref(client("adminA", claims("transport_admin")).rt, path)),
  );
  await assertFails(
    get(
      ref(
        client(
          "adminOther",
          claims("transport_admin", "branchA", "otherTenant"),
        ).rt,
        path,
      ),
    ),
  );
  await assertFails(
    get(ref(client("parent3", claims("parent", "branchA")).rt, path)),
  );
  await assertSucceeds(
    get(ref(client("parent3", claims("parent", "branchB")).rt, path)),
  );
  await admin.rt.ref(`liveTrips/tenantA/${tripId}/access/expiresAt`).set(0);
  assert.equal(await reader.readActive("tenantA", tripId), null);
  await assertFails(get(ref(driver.rt, path)));
  await service.end(scope("driver3", "branchB"), tripId);
});

test("M2 default-to-transport rehearsal counts, dry-run, rerun, conflict protection and rollback", async () => {
  const { seedLegacy } = require("../scripts/seed-legacy-migration.cjs");
  const { migrate, rollback } = require("../scripts/migrate-database.cjs");
  const manifest = await seedLegacy(admin.app);
  const dry = await migrate(manifest);
  assert.equal(dry.mode, "dry-run");
  assert.equal(dry.counts.students.source, 40);
  assert.equal(dry.counts.buses.source, 3);
  assert.equal(
    (
      await admin.db
        .collection("tenants/migrationTenant/branches/branchA/students")
        .get()
    ).size,
    0,
  );
  const applied = await migrate(manifest, { apply: true });
  const replay = await migrate(manifest, { apply: true });
  assert.equal(replay.counts.students.unchanged, 40);
  assert.equal(replay.counts.students.create, 0);
  const bus = admin.db.doc(
    "tenants/migrationTenant/branches/branchA/buses/bus1",
  );
  await bus.update({ capacity: 99 });
  await assert.rejects(migrate(manifest, { apply: true }), /conflict/);
  const rolledBack = await rollback(applied.runId);
  assert.equal(rolledBack.changed, 1);
  assert.equal((await bus.get()).data().capacity, 99);
  assert.equal(
    (
      await admin.db
        .collection("tenants/migrationTenant/branches/branchA/students")
        .get()
    ).size,
    0,
  );
  require("node:fs").writeFileSync(
    "/tmp/stopiq-m2-migration-rehearsal.json",
    JSON.stringify({ dry, applied, replay, rolledBack }, null, 2),
  );
  await bus.delete();
});

test("M2 malformed and unregistered ERP events are quarantined without snapshot writes", async () => {
  const { onErpTransportChange } = require("../lib/erp/triggers");
  await onErpTransportChange.run({
    id: "m2-bad-json",
    data: {
      message: {
        get json() {
          throw Error("Invalid JSON");
        },
      },
    },
  });
  assert.equal(
    (
      await admin.db.doc(`erpSyncFailures/${digest("m2-bad-json")}`).get()
    ).data().status,
    "invalid_event",
  );
  await onErpTransportChange.run({
    id: "m2-unregistered",
    data: {
      message: {
        json: {
          tenantId: "other",
          branchId: "unknown",
          eventId: "event1",
          entity: "student",
        },
      },
    },
  });
  assert.equal(
    (
      await admin.db
        .doc(`erpSyncFailures/${digest(["other", "unknown", "event1"])}`)
        .get()
    ).data().status,
    "unregistered_scope",
  );
  assert.equal(
    (await admin.db.collection("tenants/other/branches/unknown/students").get())
      .size,
    0,
  );
});
