/* Emulator-only authenticated driver replay. No Admin SDK and no production fallback. */
const { initializeApp, deleteApp } = require("firebase/app");
const {
  getAuth,
  connectAuthEmulator,
  signInWithEmailAndPassword,
} = require("firebase/auth");
const {
  getFirestore,
  connectFirestoreEmulator,
  doc,
  getDoc,
} = require("firebase/firestore");
const {
  getFunctions,
  connectFunctionsEmulator,
  httpsCallable,
} = require("firebase/functions");
const {
  getDatabase,
  connectDatabaseEmulator,
  ref,
  get,
  update,
  serverTimestamp,
} = require("firebase/database");
const fs = require("node:fs");
const args = process.argv.slice(2),
  arg = (name, fallback) => {
    const i = args.indexOf(name);
    return i < 0 ? fallback : args[i + 1];
  };
async function main() {
  const host = arg("--host", "127.0.0.1");
  if (!["127.0.0.1", "localhost"].includes(host))
    throw Error("Replay only permits loopback emulator hosts");
  const app = initializeApp({
    projectId: "demo-stopiq",
    apiKey: "demo-only",
    appId: "gps-replay",
    databaseURL: "https://demo-stopiq-default-rtdb.firebaseio.com",
  });
  try {
    const auth = getAuth(app),
      db = getFirestore(app, "transport"),
      rt = getDatabase(app),
      functions = getFunctions(app);
    connectAuthEmulator(auth, `http://${host}:9099`, { disableWarnings: true });
    connectFirestoreEmulator(db, host, 8080);
    connectDatabaseEmulator(rt, host, 9000);
    connectFunctionsEmulator(functions, host, 5001);
    const driver = arg("--driver", "driver1");
    await signInWithEmailAndPassword(
      auth,
      `${driver}@demo.stopiq.test`,
      "Emulator-only-123!",
    );
    const claims = (await auth.currentUser.getIdTokenResult()).claims,
      base = `tenants/${claims.tenantId}/branches/${claims.branchId}`,
      busId = arg("--bus", "bus1");
    const bus = (await getDoc(doc(db, `${base}/buses/${busId}`))).data();
    if (bus?.driverId !== auth.currentUser.uid)
      throw Error("Driver is not assigned to this bus");
    const route = (
      await getDoc(doc(db, `${base}/routes/${bus.routeId}`))
    ).data();
    const path = arg("--file", null)
      ? JSON.parse(fs.readFileSync(arg("--file"), "utf8"))
      : route.polyline;
    if (
      !Array.isArray(path) ||
      path.length < 2 ||
      path.some((p) => !Number.isFinite(p.lat) || !Number.isFinite(p.lng))
    )
      throw Error("Route needs at least two recorded {lat,lng} points");
    const {
      data: { tripId },
    } = await httpsCallable(
      functions,
      "startTrip",
    )({
      busId,
      type: arg("--type", "pickup"),
      commandId: `replay_${Date.now()}`,
    });
    const scope = `liveTrips/${claims.tenantId}/${tripId}`;
    let seq = (await get(ref(rt, `${scope}/position`))).val()?.seq ?? 0;
    const interval = Math.max(50, Number(arg("--interval", "3000"))),
      limit = Number(arg("--limit", String(path.length)));
    console.log(
      JSON.stringify({
        event: "replay_started",
        tripId,
        driver,
        points: Math.min(limit, path.length),
      }),
    );
    for (const [index, p] of path.slice(0, limit).entries()) {
      const next = path[Math.min(index + 1, path.length - 1)],
        heading =
          ((Math.atan2(next.lng - p.lng, next.lat - p.lat) * 180) / Math.PI +
            360) %
          360;
      seq++;
      const pointId = String(seq).padStart(12, "0"),
        data = {
          tenantId: claims.tenantId,
          branchId: claims.branchId,
          tripId,
          lat: p.lat,
          lng: p.lng,
          speed: p.speed ?? 8,
          heading: p.heading ?? heading,
          ts: serverTimestamp(),
          capturedAt: Date.now(),
          accuracy: 5,
          seq,
          pointId,
          status: "en_route",
        };
      await update(ref(rt, scope), {
        position: data,
        [`points/${pointId}`]: data,
      });
      if (index + 1 < Math.min(limit, path.length))
        await new Promise((resolve) => setTimeout(resolve, interval));
    }
    if (args.includes("--end"))
      await httpsCallable(functions, "endTrip")({ tripId });
    console.log(
      JSON.stringify({
        event: "replay_finished",
        tripId,
        ended: args.includes("--end"),
      }),
    );
  } finally {
    await deleteApp(app);
  }
}
main()
  .then(() => process.exit(0))
  .catch((e) => {
    console.error(e);
    process.exit(1);
  });
