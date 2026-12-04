// Exercises actual callable HTTP boundaries with emulator Auth JWTs and Storage downloads.
const assert = require("node:assert/strict");
const { seed } = require("./seed.cjs");
async function main() {
  const { db, rt, auth } = await seed();
  async function login(uid) {
    const r = await fetch(
      "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: `${uid}@demo.stopiq.test`,
          password: "Emulator-only-123!",
          returnSecureToken: true,
        }),
      },
    );
    assert.equal(r.status, 200);
    return (await r.json()).idToken;
  }
  const admin = await login("adminA"),
    parent = await login("parent1"),
    driver = await login("driver1");
  async function call(name, data, token = admin, expected = 200) {
    const response = await fetch(
      `http://127.0.0.1:5001/demo-stopiq/us-central1/${name}`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ data }),
      },
    );
    const body = await response.json();
    assert.equal(response.status, expected, `${name}: ${JSON.stringify(body)}`);
    return body.result;
  }
  const base = "tenants/tenantA/branches/branchA";
  await call("saveTransportVehicle", {
    busId: "bus1",
    plateNumber: "KA-01-AB-1234",
    capacity: 50,
    make: "Tata",
    model: "Starbus",
    documents: {},
  });
  await call("saveTransportDriver", {
    uid: "driver1",
    firstName: "Ravi",
    licenceNumber: "DEMO",
    licenceExpiry: "2027-12-31",
    active: true,
  });
  const route = (await db.doc(`${base}/routes/route1`).get()).data();
  await call("saveTransportRoute", {
    routeId: "route1",
    name: route.name,
    busId: "bus1",
    driverId: "driver1",
    stops: route.stops,
    pmStops: route.stops,
    polyline: route.polyline,
    amDeparture: "08:00",
    pmDeparture: "16:00",
  });
  const roster = await call(
    "driverTransportRoster",
    { type: "pickup" },
    driver,
  );
  assert.equal(roster.students.length, 13);
  const trip = await call(
    "startTrip",
    { busId: "bus1", type: "pickup", commandId: "m5_smoke" },
    driver,
  );
  const fleet = await call("listTransportOperations", {
    collection: "trips",
    active: true,
  });
  assert.ok(fleet.items.some((t) => t.id === trip.tripId));
  assert.equal(fleet.items.find((t) => t.id === trip.tripId).stale, true);
  assert.equal(fleet.items[0].polyline, undefined);
  const detail = await call(
    "transportTripDetail",
    { tripId: trip.tripId },
    driver,
  );
  assert.equal(detail.roster.length, 13);
  await call(
    "markAttendance",
    {
      tripId: trip.tripId,
      stopId: "stop1",
      studentIds: ["erp_student_1_1"],
      status: "boarded",
      expectedStatus: "not_boarded",
      bulk: false,
      commandId: "smoke_board",
    },
    driver,
  );
  await call("endTrip", { tripId: trip.tripId }, driver);
  const history = await call(
    "parentTransportHistory",
    { studentId: "erp_student_1_1" },
    parent,
  );
  assert.ok(history.items.some((t) => t.id === trip.tripId));
  await call(
    "parentTransportHistory",
    { studentId: "erp_student_2_1" },
    parent,
    403,
  );
  const { ReportService } = require("../lib/operations/reports");
  await new ReportService(db, rt).materialize(base, trip.tripId);
  const { day } = require("../lib/operations/common"),
    today = day(Date.now());
  for (const format of ["csv", "pdf"]) {
    const result = await call("generateTransportReport", {
      kind: "attendance",
      from: today,
      to: today,
      branchId: "branchA",
      format,
      language: "kn",
    });
    assert.equal(result.rows, 13);
    const download = await fetch(result.downloadUrl);
    assert.equal(download.status, 200);
    assert.ok((await download.arrayBuffer()).byteLength > 100);
    const expired = new URL(result.downloadUrl);
    expired.searchParams.set("expires", Date.now() - 1);
    assert.equal((await fetch(expired)).status, 403);
  }
  await call(
    "generateTransportReport",
    {
      kind: "attendance",
      from: today,
      to: today,
      branchId: "branchA",
      format: "csv",
    },
    parent,
    403,
  );
  await call("saveTransportOperationsConfig", {
    gpsRetentionDays: 90,
    retentionDryRun: true,
    officePhone: "+918000000000",
    driverContactMode: "masked",
    callThroughPhone: "",
    timeZone: "Asia/Kolkata",
  });
  const contact = await call(
    "transportContact",
    { studentId: "erp_student_1_1" },
    parent,
  );
  assert.equal(contact.driverPhone, "");
  assert.equal(contact.vehicleNumber, "KA-01-AB-1234");
  assert.equal(contact.driverFirstName, "Ravi");
  await call("deactivateTransportDriver", { uid: "driver1" });
  await call("transportTripDetail", { tripId: trip.tripId }, driver, 403);
  assert.equal(
    require("../lib/claims").transportClaims(
      (await auth.getUser("driver1")).customClaims,
    ).role,
    undefined,
  );
  assert.equal(
    (
      await rt.ref(`liveTrips/tenantA/${trip.tripId}/access/status`).get()
    ).val(),
    "closed",
  );
  console.log(
    "PASS M5 callables: scoped CRUD, route sync, live fleet/roster, child history, CSV/Kannada PDF downloads+expiry, contact masking and cached-token revocation.",
  );
}
main()
  .then(() => process.exit(0))
  .catch((e) => {
    console.error(e);
    process.exit(1);
  });
