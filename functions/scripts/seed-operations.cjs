// Emulator-only M5 fixtures. Base seed remains independently usable by M1–M4 tests.
const { seed, assertEmulators } = require("./seed.cjs");
const { ReportService, pdf } = require("../lib/operations/reports");
const { day } = require("../lib/operations/common");
const { getStorage } = require("firebase-admin/storage");
async function seedOperations(now = Date.now()) {
  assertEmulators();
  const state = await seed(),
    { db, rt } = state;
  const reports = new ReportService(db, rt);
  const iso = (n) => new Date(n).toISOString(),
    date = (n) => day(n, "Asia/Kolkata");
  const today = Date.parse(`${date(now)}T02:35:00.000Z`);
  for (const branch of ["branchA", "branchB"]) {
    const base = `tenants/tenantA/branches/${branch}`;
    await db.doc(`${base}/config/operations`).set({
      tenantId: "tenantA",
      branchId: branch,
      gpsRetentionDays: 90,
      retentionDryRun: true,
      officePhone: "+918000000000",
      driverContactMode: "masked",
      callThroughPhone: "",
      timeZone: "Asia/Kolkata",
    });
  }
  for (let r = 1; r <= 3; r++) {
    const branchId = r === 3 ? "branchB" : "branchA",
      base = `tenants/tenantA/branches/${branchId}`;
    const route = (await db.doc(`${base}/routes/route${r}`).get()).data();
    await db.doc(`${base}/drivers/driver${r}`).set({
      uid: `driver${r}`,
      tenantId: "tenantA",
      branchId,
      firstName: ["Ravi", "Anil", "Kumar"][r - 1],
      phone: `+91800000000${r}`,
      licenceNumber: `KA-DEMO-${r}`,
      licenceExpiry: date(now + (r === 1 ? 7 : 30) * 86400000),
      active: true,
    });
    await db
      .doc(`driverAccess/driver${r}`)
      .set({ active: true, tenantId: "tenantA", branchId });
    await rt.ref(`driverAccess/driver${r}`).set({ active: true });
    await db.doc(`_erpFixtures/tenantA_${branchId}/staff/staff${r}`).set({
      staffId: `staff${r}`,
      uid: `driver${r}`,
      displayName: ["Ravi", "Anil", "Kumar"][r - 1],
      phone: `+91800000000${r}`,
    });
    const documentPath = `${base}/vehicleDocuments/bus${r}/insurance.pdf`;
    if (process.env.FIREBASE_STORAGE_EMULATOR_HOST)
      await getStorage()
        .bucket("demo-stopiq.appspot.com")
        .file(documentPath)
        .save(
          await pdf(
            [{ vehicle: `DEMO-${r}`, expiry: date(now + 30 * 86400000) }],
            "Emulator insurance fixture",
          ),
          { contentType: "application/pdf", resumable: false },
        );
    await db.doc(`${base}/buses/bus${r}`).update({
      make: "Tata",
      model: "Starbus",
      capacity: r === 2 ? 10 : 50,
      insuranceExpiry: date(now + 30 * 86400000),
      fitnessExpiry: date(now + 7 * 86400000),
      permitExpiry: date(now - 86400000),
      documents: process.env.FIREBASE_STORAGE_EMULATOR_HOST
        ? { insurance: documentPath }
        : {},
    });
    await db.doc(`${base}/routes/route${r}`).update({
      amDeparture: "08:00",
      pmDeparture: "16:00",
      pmStops: route.stops.map((s) => ({ ...s, scheduledTime: "16:10" })),
    });
    const students = (
      await db
        .collection(`${base}/students`)
        .where("routeId", "==", `route${r}`)
        .get()
    ).docs;
    for (let offset = 1; offset <= 30; offset++) {
      const start = today - offset * 86400000,
        tripId = `history_${r}_${date(start)}`;
      const trip = {
        tenantId: "tenantA",
        branchId,
        schoolId: branchId,
        tripId,
        busId: `bus${r}`,
        routeId: `route${r}`,
        driverId: `driver${r}`,
        guardianUids: [`parent${r}`],
        type: "pickup",
        status: "completed",
        startedAt: iso(start),
        completedAt: iso(start + (1800 + r * 60) * 1000),
        scheduledDeparture: "08:00",
        stops: route.stops,
        polyline: route.polyline,
        stopStates: {
          [`stop${r}`]: { status: "arrived", at: iso(start - 3 * 60000) },
        },
        summary: {
          distanceMeters: 3000 + r * 1000,
          durationSeconds: 1800 + r * 60,
          stationarySeconds: 180,
          sampleCount: 30,
          delayMinutes: 2,
        },
      };
      const batch = db.batch();
      batch.set(db.doc(`${base}/trips/${tripId}`), trip);
      for (const student of students) {
        const a = {
          ...student.data(),
          studentName: student.data().displayName,
          studentId: student.id,
          tripId,
          status: "deboarded",
          boardedAt: iso(start + 5 * 60000),
          deboardedAt: iso(start + 25 * 60000),
        };
        batch.set(
          db.doc(`${base}/trips/${tripId}/attendance/${student.id}`),
          a,
        );
        for (const [to, minutes] of [
          ["boarded", 5],
          ["deboarded", 25],
        ])
          batch.set(
            db.doc(`${base}/trips/${tripId}/events/${student.id}_${to}`),
            { ...a, to, at: iso(start + minutes * 60000) },
          );
      }
      batch.set(db.doc(`${base}/notificationEvents/history_${tripId}`), {
        tenantId: "tenantA",
        branchId,
        tripId,
        busId: `bus${r}`,
        eventKey: `history_${tripId}`,
        type: "trip_ended",
        createdAt: start,
        deliveredCount: 1,
        failedCount: 0,
        status: "complete",
        studentIds: students.map((d) => d.id),
      });
      await batch.commit();
      await rt.ref(`liveTrips/tenantA/${tripId}`).set({
        access: {
          branchId,
          driverId: `driver${r}`,
          status: "completed",
          guardians: { [`parent${r}`]: true },
          expiresAt: start,
        },
        points: Object.fromEntries(
          route.polyline
            .slice(0, 5)
            .map((p, i) => [
              `p${i}`,
              { ...p, seq: i + 1, capturedAt: start + i * 5000 },
            ]),
        ),
      });
      await reports.materialize(base, tripId);
    }
  }
  for (const branch of ["branchA", "branchB"])
    for (let offset = 1; offset <= 30; offset++)
      await reports.daily(
        `tenants/tenantA/branches/${branch}`,
        date(today - offset * 86400000),
      );
  const base = "tenants/tenantA/branches/branchA";
  const old = (
    await db.doc(`${base}/trips/history_1_${date(today - 30 * 86400000)}`).get()
  ).data();
  await db.doc(`${base}/trips/retention_old`).set({
    ...old,
    tripId: "retention_old",
    startedAt: iso(today - 121 * 86400000),
    completedAt: iso(today - 120 * 86400000),
  });
  await rt.ref("liveTrips/tenantA/retention_old").set({
    access: { status: "completed" },
    points: {
      a: { lat: 13, lng: 77, seq: 1 },
      b: { lat: 13.0001, lng: 77.0001, seq: 2 },
      c: { lat: 13.0002, lng: 77.0002, seq: 3 },
    },
  });
  // One student without a transport link, using the ERP fixture rather than a client snapshot write.
  await db.doc("_erpFixtures/tenantA_branchA/students/unassigned").set({
    tenantId: "tenantA",
    branchId: "branchA",
    studentId: "unassigned",
    displayName: "Unassigned demo student",
    classId: "class1",
    photoUrl: null,
    revision: 1,
    active: true,
    transport: null,
  });
  await db
    .doc("_erpFixtures/tenantA_branchA/guardians/unassigned")
    .set({ guardianUids: ["parent1"] });
  const { ErpSyncService } = require("../lib/erp/sync"),
    { EmulatorErpGateway } = require("../lib/erp/gateway");
  await new ErpSyncService(db, rt, new EmulatorErpGateway(db)).reconcile(
    { tenantId: "tenantA", branchId: "branchA" },
    "m5-seed",
  );
  const b = "tenants/tenantA/branches/branchB",
    route = (await db.doc(`${b}/routes/route3`).get()).data();
  await db.doc(`${b}/trips/stale_demo`).set({
    tenantId: "tenantA",
    branchId: "branchB",
    tripId: "stale_demo",
    busId: "bus3",
    driverId: "driver3",
    routeId: "route3",
    guardianUids: ["parent3"],
    type: "pickup",
    status: "in_progress",
    startedAt: iso(now - 600000),
    stops: route.stops,
    polyline: route.polyline,
  });
  await db
    .doc(`${b}/buses/bus3`)
    .update({ activeTripId: "stale_demo", status: "en_route" });
  await rt.ref("liveTrips/tenantA/stale_demo").set({
    access: {
      branchId: "branchB",
      driverId: "driver3",
      status: "active",
      expiresAt: now + 8 * 3600000,
      guardians: { parent3: true },
    },
    position: {
      lat: 13.031,
      lng: 77.59,
      ts: now - 600000,
      capturedAt: now - 600000,
      speed: 0,
      heading: 0,
      status: "stopped",
    },
    eta: {},
  });
  const event = {
    tenantId: "tenantA",
    branchId: "branchB",
    tripId: "stale_demo",
    busId: "bus3",
    type: "sos_alert",
    eventKey: "sos_demo",
    createdAt: now - 300000,
    message: "Emulator incident: assistance requested",
    studentIds: [],
    adminOnly: true,
    deliveredCount: 0,
    failedCount: 0,
  };
  await db.doc(`${b}/notificationEvents/sos_demo`).set(event);
  await db.doc(`${b}/incidents/sos_demo`).set({
    eventKey: "sos_demo",
    tripId: "stale_demo",
    createdAt: now - 300000,
    status: "open",
  });
  return {
    ...state,
    fixture: {
      from: date(today - 30 * 86400000),
      to: date(today - 86400000),
      trips: 90,
      distanceMeters: 450000,
      durationSeconds: 172800,
      boarded: 1200,
    },
  };
}
module.exports = { seedOperations };
if (require.main === module)
  seedOperations()
    .then((s) => {
      console.log(JSON.stringify(s.fixture));
      process.exit(0);
    })
    .catch((e) => {
      console.error(e);
      process.exit(1);
    });
