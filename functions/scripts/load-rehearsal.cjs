// Local service-handler rehearsal. Uses real emulator stores, never FCM/network delivery.
const fs = require("node:fs"),
  { performance } = require("node:perf_hooks");
const { initializeApp } = require("firebase-admin/app"),
  { getAuth } = require("firebase-admin/auth"),
  { getFirestore } = require("firebase-admin/firestore"),
  { getDatabase } = require("firebase-admin/database");
const { assertEmulators } = require("./seed.cjs"),
  { TelemetryService } = require("../lib/telemetry"),
  { NotificationService } = require("../lib/notifications/service");
const arg = (name, fallback) => {
  const i = process.argv.indexOf(name);
  return i < 0 ? fallback : process.argv[i + 1];
};
const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
async function pool(items, fn, limit = 20) {
  let i = 0;
  await Promise.all(
    Array.from({ length: Math.min(limit, items.length) }, async () => {
      while (i < items.length) {
        const index = i++;
        await fn(items[index], index);
      }
    }),
  );
}
const samples = {};
let transientRetries = 0;
async function measure(name, fn) {
  const start = performance.now();
  try {
    for (let attempt = 0; ; attempt++) {
      try {
        return await fn();
      } catch (error) {
        if (attempt >= 4 || ![4, 9, 10, 14].includes(Number(error.code)))
          throw error;
        transientRetries++;
        await pause(100 * 2 ** attempt);
      }
    }
  } finally {
    (samples[name] ??= []).push(performance.now() - start);
  }
}
async function main() {
  assertEmulators();
  const ticks = Number(arg("--ticks", 12)),
    interval = Number(arg("--interval-ms", 5000));
  if (
    !Number.isInteger(ticks) ||
    ticks < 1 ||
    ticks > 720 ||
    interval < 0 ||
    interval > 30000
  )
    throw Error("Invalid bounded load parameters");
  const app = initializeApp({
      projectId: "demo-stopiq",
      databaseURL: "http://127.0.0.1:9000?ns=demo-stopiq-default-rtdb",
    }),
    db = getFirestore(app, "transport"),
    rt = getDatabase(app),
    auth = getAuth(app),
    tenantId = "rehearsal_school",
    branchId = "rehearsal_branch",
    base = `tenants/${tenantId}/branches/${branchId}`;
  await db.recursiveDelete(db.doc(`tenants/${tenantId}`));
  await rt.ref(`liveTrips/${tenantId}`).remove();
  const users = Array.from({ length: 600 }, (_, i) => ({
    uid: `rehearsal_parent_${i}`,
    customClaims: { transport: { tenantId, branchId, role: "parent" } },
  }));
  const imported = await auth.importUsers(users);
  if (imported.failureCount)
    throw Error("Synthetic auth fixture import failed");
  const trips = [];
  for (let bus = 0; bus < 20; bus++) {
    const routeId = `route_${bus}`,
      busId = `bus_${bus}`,
      tripId = `trip_${bus}`,
      driverId = `rehearsal_driver_${bus}`;
    const stops = [
      {
        stopId: `stop_${bus}`,
        name: "Synthetic stop",
        lat: 13,
        lng: 77,
        sequence: 1,
        scheduledTime: "08:00",
      },
    ];
    const trip = {
      tenantId,
      branchId,
      routeId,
      busId,
      tripId,
      driverId,
      type: "pickup",
      status: "in_progress",
      startedAt: new Date().toISOString(),
      stops,
      polyline: [
        { lat: 13.01, lng: 77 },
        { lat: 13, lng: 77 },
      ],
      stopStates: {},
      guardianUids: users.slice(bus * 30, bus * 30 + 30).map((u) => u.uid),
    };
    trips.push(trip);
    const batch = db.batch();
    batch.set(db.doc(`${base}/trips/${tripId}`), trip);
    batch.set(db.doc(`${base}/routes/${routeId}`), {
      ...trip,
      name: "Synthetic route",
    });
    for (let j = 0; j < 30; j++) {
      const i = bus * 30 + j,
        uid = users[i].uid,
        studentId = `student_${i}`;
      batch.set(db.doc(`${base}/students/${studentId}`), {
        tenantId,
        branchId,
        studentId,
        displayName: `Synthetic ${i}`,
        classId: "synthetic_class",
        busId,
        routeId,
        stopId: stops[0].stopId,
        guardianUids: [uid],
        active: true,
      });
      batch.set(db.doc(`${base}/trips/${tripId}/attendance/${studentId}`), {
        tenantId,
        branchId,
        studentId,
        stopId: stops[0].stopId,
        driverId,
        guardianUids: [uid],
        status: "not_boarded",
      });
      batch.set(db.doc(`${base}/users/${uid}`), {
        tenantId,
        branchId,
        uid,
        role: "parent",
      });
      batch.set(db.doc(`${base}/users/${uid}/devices/load`), {
        tenantId,
        branchId,
        role: "parent",
        token: `not-a-real-fcm-token-${i}`,
        platform: "android",
        lastSeen: Date.now(),
      });
    }
    await batch.commit();
    await rt.ref(`liveTrips/${tenantId}/${tripId}/access`).set({
      branchId,
      driverId,
      status: "active",
      expiresAt: Date.now() + 3600000,
      guardians: Object.fromEntries(
        trip.guardianUids.map((uid) => [uid, true]),
      ),
    });
  }
  const telemetry = new TelemetryService(db, rt),
    notifications = new NotificationService(db, rt),
    started = performance.now();
  let writes = 0;
  await pool(trips, (t) =>
    measure("trip_detection", () => notifications.tripChanged(undefined, t)),
  );
  for (let tick = 1; tick <= ticks; tick++) {
    const tickStart = performance.now();
    await pool(trips, async (t) => {
      const point = {
        tenantId,
        branchId,
        tripId: t.tripId,
        pointId: `p_${tick}`,
        seq: tick,
        capturedAt: Date.now(),
        ts: Date.now(),
        lat: 13.01 - (tick / ticks) * 0.01,
        lng: 77,
        speed: 8,
        heading: 180,
        accuracy: 5,
        status: "en_route",
      };
      await measure("rtdb_atomic_write", () =>
        rt
          .ref(`liveTrips/${tenantId}/${t.tripId}`)
          .update({ position: point, [`points/${point.pointId}`]: point }),
      );
      writes += 2;
      await measure("eta_handler", () => telemetry.update(tenantId, t.tripId));
      await measure("position_detection", () =>
        notifications.position(tenantId, t.tripId),
      );
    });
    if (tick < ticks)
      await pause(Math.max(0, interval - (performance.now() - tickStart)));
  }
  const peakSeconds = (performance.now() - started) / 1000,
    events = (await db.collection(`${base}/notificationEvents`).get()).docs;
  await pool(events, (e) =>
    measure("fanout_handler", () => notifications.prepare(e.ref.path)),
  );
  const deliveries = (
    await db
      .collectionGroup("deliveries")
      .where("tenantId", "==", tenantId)
      .get()
  ).docs;
  const oldest = deliveries.length
      ? Math.min(...deliveries.map((d) => d.data().createdAt))
      : Date.now(),
    backlogPeak = deliveries.length,
    oldestAgeSecondsBeforeDrain = (Date.now() - oldest) / 1000;
  await pool(
    deliveries,
    (d) =>
      measure("send_handler_dry_run", () =>
        notifications.send(
          d.ref.path,
          () => {
            throw Error("Real sender prohibited");
          },
          true,
        ),
      ),
    10,
  );
  const remaining = (
    await db
      .collectionGroup("deliveries")
      .where("tenantId", "==", tenantId)
      .get()
  ).docs.filter(
    (d) => !["done", "suppressed", "dead"].includes(d.data().status),
  );
  const stats = Object.fromEntries(
    Object.entries(samples).map(([name, values]) => {
      const sorted = [...values].sort((a, b) => a - b);
      return [
        name,
        {
          invocations: values.length,
          p50Ms: sorted[Math.floor(sorted.length * 0.5)],
          p95Ms:
            sorted[
              Math.min(sorted.length - 1, Math.floor(sorted.length * 0.95))
            ],
          maxMs: sorted.at(-1),
        },
      ];
    }),
  );
  const report = {
    environment:
      "local Firebase emulators; handlers invoked in-process, not deployed Functions",
    buses: 20,
    students: 600,
    ticks,
    configuredIntervalMs: interval,
    peakSeconds,
    atomicGpsWrites: 20 * ticks,
    rtdbChildWrites: writes,
    observedChildWritesPerSecond: writes / peakSeconds,
    targetAtomicWritesPerSecond: 4,
    events: events.length,
    deliveries: deliveries.length,
    backlog: {
      kind: "durable outbox; Pub/Sub metrics unavailable in this local rehearsal",
      peak: backlogPeak,
      oldestAgeSecondsBeforeDrain,
      remaining: remaining.length,
    },
    handlers: stats,
    realPushes: 0,
    transientRetries,
    cloudFunctionLatency: null,
    pubsubBacklog: null,
  };
  fs.writeFileSync(
    arg("--out", "/tmp/stopiq-m6-load.json"),
    JSON.stringify(report, null, 2),
  );
  console.log(JSON.stringify(report));
  await app.delete();
}
main()
  .then(() => process.exit(0))
  .catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
