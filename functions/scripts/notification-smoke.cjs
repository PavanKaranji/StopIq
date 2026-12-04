// Full actual-trigger/PubSub smoke: runs only against demo loopback emulators.
const assert = require("node:assert/strict");
const { seed } = require("./seed.cjs");
const { execFile } = require("node:child_process");
const run = require("node:util").promisify(execFile);
async function waitFor(fn, label) {
  const until = Date.now() + 60000;
  while (Date.now() < until) {
    const value = await fn();
    if (value) return value;
    await new Promise((r) => setTimeout(r, 250));
  }
  throw Error(`Timed out: ${label}`);
}
async function main() {
  const { app, db, rt } = await seed();
  try {
    const base = "tenants/tenantA/branches/branchA";
    // Avoid clock-dependent schedule delay in this exact-sequence fixture.
    await db
      .doc(`${base}/config/notifications_route1`)
      .set({ delayMinutes: 120 });
    const time = new Intl.DateTimeFormat("en-GB", {
      timeZone: "Asia/Kolkata",
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23",
    }).format(Date.now() + 30 * 60000);
    const routeRef = db.doc(`${base}/routes/route1`),
      route = (await routeRef.get()).data();
    route.stops[0].scheduledTime = time;
    await routeRef.update({ stops: route.stops });
    async function signIn(uid) {
      const r = await fetch(
        "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-only",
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
      return (await r.json()).idToken;
    }
    const driver = await signIn("driver1"),
      parent = await signIn("parent1");
    async function call(name, data, token = driver) {
      const r = await fetch(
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
      const body = await r.json();
      assert.equal(r.status, 200, JSON.stringify(body));
      return body.result;
    }
    await call(
      "registerNotificationDevice",
      {
        deviceId: "smokePhone",
        token: "emulator_notification_token_only",
        platform: "android",
        appVersion: "1",
        locale: "en",
      },
      parent,
    );
    const { tripId } = await call("startTrip", {
      busId: "bus1",
      type: "drop",
      commandId: "notificationSmoke",
    });
    const events = () =>
      db
        .collection(`${base}/notificationEvents`)
        .where("tripId", "==", tripId)
        .get();
    const has = async (type) =>
      (await events()).docs.some((d) => d.data().type === type);
    await waitFor(() => has("trip_started"), "start event");
    await run(
      process.execPath,
      [
        "scripts/replay-gps.cjs",
        "--type",
        "drop",
        "--interval",
        "250",
        "--limit",
        "30",
      ],
      { timeout: 60000 },
    );
    await waitFor(() => has("bus_arrived"), "arrived event");
    const studentIds = Array.from(
      { length: 13 },
      (_, i) => `erp_student_1_${i + 1}`,
    );
    await call("markAttendance", {
      tripId,
      stopId: "stop1",
      studentIds,
      status: "boarded",
      bulk: true,
      commandId: "smokeBoard",
    });
    await waitFor(() => has("student_boarded"), "boarded event");
    await call("markAttendance", {
      tripId,
      stopId: "stop1",
      studentIds,
      status: "deboarded",
      bulk: true,
      commandId: "smokeDrop",
    });
    await waitFor(() => has("student_dropped"), "dropped event");
    // Replay the exact last point through the Admin emulator to force a duplicate trigger.
    const position = rt.ref(`liveTrips/tenantA/${tripId}/position`),
      old = (await position.get()).val();
    await position.set({ ...old, ts: old.ts + 1 });
    await call("advanceStop", { tripId, stopId: "stop1", status: "completed" });
    await call("endTrip", { tripId });
    await call("endTrip", { tripId });
    await waitFor(() => has("trip_ended"), "end event");
    await waitFor(async () => {
      const e = await events();
      return (
        e.size === 6 && e.docs.every((d) => d.data().status === "complete")
      );
    }, "six completed event logs");
    const rows = (await events()).docs
      .map((d) => d.data())
      .sort((a, b) => a.createdAt - b.createdAt);
    assert.deepEqual(
      rows.map((d) => d.type),
      [
        "trip_started",
        "bus_approaching",
        "bus_arrived",
        "student_boarded",
        "student_dropped",
        "trip_ended",
      ],
    );
    for (const e of rows) {
      assert.equal(e.recipientsCount, 1);
      assert.equal(e.deliveredCount, 0);
      assert.equal(e.failedCount, 0);
      const deliveries = (
        await db
          .collection(`${base}/notificationEvents/${e.key}/deliveries`)
          .get()
      ).docs;
      assert.equal(deliveries.length, 1);
      assert.equal(deliveries[0].data().wouldSend, 1);
      assert.equal(
        (await deliveries[0].ref.collection("attempts").get()).size,
        1,
      );
    }
    assert.equal(
      (
        await db
          .collection(`${base}/users/parent1/inbox`)
          .where("tripId", "==", tripId)
          .get()
      ).size,
      6,
    );
    console.log(
      "PASS M4: assigned-driver GPS simulator -> exact six events -> Pub/Sub -> six grouped dry-run inbox/log entries; duplicate replay/end produces no duplicates.",
    );
  } finally {
    await app.delete();
  }
}
main()
  .then(() => process.exit(0))
  .catch((e) => {
    console.error(e);
    process.exit(1);
  });
