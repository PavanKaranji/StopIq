const { initializeApp, getApps } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getDatabase } = require("firebase-admin/database");
const { getAuth } = require("firebase-admin/auth");
function assertEmulators() {
  for (const key of [
    "FIRESTORE_EMULATOR_HOST",
    "FIREBASE_DATABASE_EMULATOR_HOST",
    "FIREBASE_AUTH_EMULATOR_HOST",
  ]) {
    if (!/^(127\.0\.0\.1|localhost):\d+$/.test(process.env[key] || ""))
      throw Error(`${key} must target a loopback emulator`);
  }
  if (
    process.env.GCLOUD_PROJECT &&
    process.env.GCLOUD_PROJECT !== "demo-stopiq"
  )
    throw Error("Only demo-stopiq is permitted");
}
async function seed() {
  assertEmulators();
  process.env.GCLOUD_PROJECT ??= "demo-stopiq";
  const app =
    getApps()[0] ||
    initializeApp({
      projectId: "demo-stopiq",
      databaseURL: "http://127.0.0.1:9000?ns=demo-stopiq-default-rtdb",
    });
  const db = getFirestore(app, "transport"),
    rt = getDatabase(app),
    auth = getAuth(app);
  const claims = (branchId, role) => ({ tenantId: "tenantA", branchId, role });
  const users = [
    ["adminA", "branchA", "transport_admin"],
    ["adminB", "branchB", "transport_admin"],
    ["driver1", "branchA", "driver"],
    ["driver2", "branchA", "driver"],
    ["driver3", "branchB", "driver"],
    ["parent1", "branchA", "parent"],
    ["parent2", "branchA", "parent"],
    ["parent3", "branchB", "parent"],
  ];
  for (const [uid, branch, role] of users) {
    try {
      await auth.createUser({
        uid,
        email: `${uid}@demo.stopiq.test`,
        password: "Emulator-only-123!",
        displayName: uid,
      });
    } catch (e) {
      if (
        e.code !== "auth/uid-already-exists" &&
        e.code !== "auth/email-already-exists"
      )
        throw e;
    }
    const guardianOf =
      role === "parent"
        ? Array.from(
            { length: uid === "parent3" ? 14 : 13 },
            (_, i) => `erp_student_${uid.slice(-1)}_${i + 1}`,
          )
        : [];
    const existingUser = await auth.getUser(uid);
    await auth.setCustomUserClaims(uid, {
      ...existingUser.customClaims,
      ...claims(branch, role),
      guardianOf,
    });
    await db.doc(`tenants/tenantA/branches/${branch}/users/${uid}`).set({
      ...claims(branch, role),
      uid,
      name: uid,
      schoolId: branch,
      email: `${uid}@demo.stopiq.test`,
      createdAt: new Date(0).toISOString(),
      updatedAt: new Date(0).toISOString(),
    });
  }
  for (let r = 1; r <= 3; r++) {
    const branchId = r === 3 ? "branchB" : "branchA",
      base = db.doc(`tenants/tenantA/branches/${branchId}`),
      scope = { tenantId: "tenantA", branchId, schoolId: branchId },
      guardianUids = [`parent${r}`];
    const stop = {
      stopId: `stop${r}`,
      name: `Stop ${r}`,
      lat: 13.028 + r * 0.001,
      lng: 77.59,
      sequence: 1,
      scheduledTime: "08:00",
    };
    await base.set({ ...scope, name: branchId });
    await base
      .collection("config")
      .doc("default")
      .set({ ...scope, averageSpeedKmh: 20, geofenceRadiusMeters: 500 });
    await base
      .collection("buses")
      .doc(`bus${r}`)
      .set({
        ...scope,
        busId: `bus${r}`,
        plateNumber: `DEMO-${r}`,
        capacity: 50,
        driverId: `driver${r}`,
        routeId: `route${r}`,
        status: "offline",
        activeTripId: null,
        guardianUids,
      });
    await base
      .collection("routes")
      .doc(`route${r}`)
      .set({
        ...scope,
        routeId: `route${r}`,
        name: `Route ${r}`,
        driverId: `driver${r}`,
        busId: `bus${r}`,
        routeSetupStatus: "active",
        stops: [stop],
        polyline: Array.from({ length: 30 }, (_, i) => ({
          lat: stop.lat - 0.0029 + i * 0.0001,
          lng: stop.lng - 0.0029 + i * 0.0001,
        })),
        guardianUids,
      });
    const count = r === 3 ? 14 : 13;
    for (let i = 1; i <= count; i++) {
      const studentId = `erp_student_${r}_${i}`;
      const fixture = db.doc(`_erpFixtures/tenantA_${branchId}`);
      await fixture
        .collection("students")
        .doc(studentId)
        .set({
          tenantId: "tenantA",
          branchId,
          studentId,
          displayName: `Demo student ${r}-${i}`,
          classId: "class1",
          photoUrl: null,
          revision: 1,
          active: true,
          transport: {
            routeId: `route${r}`,
            pickupStopId: stop.stopId,
            dropStopId: stop.stopId,
            academicYearId: "2026_27",
            status: "active",
          },
        });
      await fixture
        .collection("guardians")
        .doc(studentId)
        .set({ guardianUids });
    }
  }
  await rt.ref("liveTrips").remove();
  for (const branchId of ["branchA", "branchB"]) {
    const scope = { tenantId: "tenantA", branchId };
    const fixture = db.doc(`_erpFixtures/tenantA_${branchId}`);
    await fixture.set({
      ...scope,
      name: branchId,
      academicYearId: "2026_27",
      revision: 1,
    });
    await fixture
      .collection("classes")
      .doc("class1")
      .set({ ...scope, classId: "class1", name: "Class 1" });
    await db
      .doc(`erpSyncScopes/tenantA_${branchId}`)
      .set({ ...scope, enabled: true });
  }
  const { EmulatorErpGateway } = require("../lib/erp/gateway");
  const { ErpSyncService } = require("../lib/erp/sync");
  await new ErpSyncService(
    db,
    rt,
    new EmulatorErpGateway(db),
  ).reconcileRegistered("seed");
  return { db, rt, auth, app };
}
module.exports = { seed, assertEmulators };
if (require.main === module)
  seed()
    .then(() => {
      console.log(
        "Seeded demo-stopiq: 1 tenant, 2 branches, 3 routes, 40 ERP snapshot fixtures, 3 drivers. Password: Emulator-only-123!",
      );
      process.exit(0);
    })
    .catch((e) => {
      console.error(e);
      process.exit(1);
    });
