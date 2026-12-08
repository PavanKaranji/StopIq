const {
  config,
  read,
  save,
  root,
  path,
  json,
  until,
  sleep,
} = require("./common.cjs");
const c = config();
require("./common.cjs").activate(c);
const { phoneLogin, erpLogin, call } = require("./session.cjs");
const { services, firebase } = require("./seed.cjs");
const args = process.argv.slice(2),
  value = (name, fallback) =>
    args.includes(name) ? args[args.indexOf(name) + 1] : fallback;
async function main() {
  const a = read("accounts.json"),
    number = Number(value("--driver", "1")),
    driver = a.drivers.find((d) => d.number === number),
    route = a.routes.find((r) => r.driverId === driver?.uid);
  if (!route) throw Error("Choose driver 1, 2 or 3");
  let session = await phoneLogin(driver);
  const parent = a.parents.find((p) =>
    a.students.some(
      (s) => s.routeId === route.routeId && s.parent === p.subject,
    ),
  );
  const parentSession = await erpLogin(parent.email, "parent", parent);
  const { fb, pool } = services(c),
    { app, db } = firebase(fb);
  await pool.end();
  try {
    const trip = await call(
        "startTrip",
        {
          busId: route.busId,
          type: "pickup",
          commandId: `b4-gps-${Date.now()}`,
        },
        session.idToken,
      ),
      tripId = trip.tripId;
    save("live-demo.json", {
      tripId,
      routeId: route.routeId,
      driver,
      tenantId: driver.tenantId,
      branchId: driver.branchId,
    });
    const rt = `http://127.0.0.1:9000/liveTrips/${driver.tenantId}/${tripId}`;
    let seq = 0;
    const current = await fetch(
      `${rt}/position.json?ns=demo-stopiq-default-rtdb&auth=${encodeURIComponent(session.idToken)}`,
    );
    if (current.ok) seq = (await current.json())?.seq ?? 0;
    const base = `tenants/${driver.tenantId}/branches/${driver.branchId}`;
    const events = () =>
      db
        .collection(`${base}/notificationEvents`)
        .where("tripId", "==", tripId)
        .get();
    const has = async (type, stopId) =>
      (await events()).docs.some(
        (d) =>
          d.data().type === type && (!stopId || d.data().stopId === stopId),
      );
    console.log(
      `Trip ${tripId}; parent ${parent.email}; authenticated driver ${number}. Open parent live tracking and inbox.`,
    );
    const etaSamples = [],
      interval = Math.max(500, Number(value("--interval", "1500")));
    for (const [i, p] of route.polyline.entries()) {
      if (session.grantExpiresAt < Date.now() + 60000)
        session = await phoneLogin(driver);
      const pointId = String(++seq).padStart(12, "0");
      const data = {
        tenantId: driver.tenantId,
        branchId: driver.branchId,
        tripId,
        ...p,
        speed: 8,
        heading: 22,
        ts: { ".sv": "timestamp" },
        capturedAt: Date.now(),
        accuracy: 5,
        seq,
        pointId,
        status: "en_route",
      };
      const r = await fetch(
        `${rt}.json?ns=demo-stopiq-default-rtdb&auth=${encodeURIComponent(session.idToken)}`,
        {
          method: "PATCH",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ position: data, [`points/${pointId}`]: data }),
        },
      );
      if (!r.ok) throw Error(`Driver telemetry denied: ${r.status}`);
      const stop = route.stops.find((s) => s.lat === p.lat && s.lng === p.lng);
      if (i % 10 === 0) {
        const response = await fetch(
          `${rt}/position.json?ns=demo-stopiq-default-rtdb&auth=${encodeURIComponent(parentSession.idToken)}`,
        );
        if (!response.ok)
          throw Error(`Parent position denied: ${response.status}`);
        const position = await response.json();
        console.log(
          `point ${i + 1}/${route.polyline.length}: parent sees sequence ${position.seq}`,
        );
        const eta = await fetch(
          `${rt}/eta.json?ns=demo-stopiq-default-rtdb&auth=${encodeURIComponent(parentSession.idToken)}`,
        );
        if (eta.ok) etaSamples.push(await eta.json());
      }
      if (stop) {
        await until(
          () => has("bus_arrived", stop.stopId),
          `arrival ${stop.stopId}`,
          60000,
        );
        const students = a.students
          .filter(
            (s) => s.routeId === route.routeId && s.stopId === stop.stopId,
          )
          .map((s) => s.studentId);
        await call(
          "markAttendance",
          {
            tripId,
            stopId: stop.stopId,
            studentIds: students,
            status: "boarded",
            bulk: true,
            commandId: `b4-board-${stop.stopId}`,
          },
          session.idToken,
        );
        await until(
          () => has("student_boarded", stop.stopId),
          `boarding ${stop.stopId}`,
          60000,
        );
        await call(
          "advanceStop",
          { tripId, stopId: stop.stopId, status: "completed" },
          session.idToken,
        );
        console.log(
          `${stop.name}: approaching → arrived → ${students.length} boarded`,
        );
      }
      if (i < route.polyline.length - 1) await sleep(interval);
    }
    if (args.includes("--end")) {
      await call("endTrip", { tripId }, session.idToken);
      await until(() => has("trip_ended"), "trip-ended event", 60000);
      const denied = await fetch(
        `${rt}/position.json?ns=demo-stopiq-default-rtdb&auth=${encodeURIComponent(parentSession.idToken)}`,
      );
      if (![401, 403].includes(denied.status))
        throw Error("Parent live access remained open after trip end");
    }
    await until(
      async () => {
        const rows = await events();
        return (
          rows.size >= 7 &&
          rows.docs.every((d) => d.data().status === "complete")
        );
      },
      "dry-run notification fan-out",
      90000,
    );
    const rows = (await events()).docs.map((d) => ({
      key: d.id,
      type: d.data().type,
      stopId: d.data().stopId,
      status: d.data().status,
      recipientsCount: d.data().recipientsCount,
      deliveredCount: d.data().deliveredCount,
      failedCount: d.data().failedCount,
    }));
    const inboxUrl = `http://127.0.0.1:8080/v1/projects/demo-stopiq/databases/transport/documents/${base}/users/${parent.uid}/inbox?pageSize=100`;
    const inbox = await json(inboxUrl, undefined, {
      authorization: `Bearer ${parentSession.idToken}`,
    });
    const entries = (inbox.documents ?? []).filter(
      (d) => d.fields.tripId?.stringValue === tripId,
    );
    if (
      !entries.some((d) => d.fields.type?.stringValue === "bus_approaching") ||
      !entries.some((d) => d.fields.type?.stringValue === "bus_arrived") ||
      !entries.some((d) => d.fields.type?.stringValue === "student_boarded")
    )
      throw Error("Parent inbox missing expected events");
    if (
      new Set(etaSamples.filter(Boolean).map((e) => JSON.stringify(e.stops)))
        .size < 2
    )
      throw Error("ETA did not change");
    save("gps-evidence.json", {
      node: process.version,
      tripId,
      driver: driver.uid,
      parent: parent.uid,
      points: route.polyline.length,
      etaChanged: true,
      parentInboxEntries: entries.length,
      events: rows,
      ended: args.includes("--end"),
      at: new Date().toISOString(),
    });
    console.log(
      JSON.stringify(
        {
          tripId,
          etaChanged: true,
          notificationEvents: rows.length,
          parentInboxEntries: entries.length,
          dryRun: true,
          ended: args.includes("--end"),
        },
        null,
        2,
      ),
    );
    console.log(
      args.includes("--end")
        ? "Trip ended: live parent access is now closed."
        : "Trip left active for revocation demo. Use ./scripts/demo-revoke or revoke this driver in the ERP web screen.",
    );
  } finally {
    await app.delete();
  }
}
main()
  .then(() => process.exit())
  .catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
