// Explicit reviewed JSON -> completed historical trips. Emulator-only; dry-run default.
const fs = require("node:fs");
const { createHash } = require("node:crypto");
const { initializeApp, getApps } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { assertEmulators } = require("./seed.cjs");
const { id, scopeSchema } = require("../lib/transport");
const canonical = (x) =>
  Array.isArray(x)
    ? x.map(canonical)
    : x && typeof x === "object"
      ? Object.fromEntries(
          Object.keys(x)
            .sort()
            .map((k) => [k, canonical(x[k])]),
        )
      : x;
const hash = (x) =>
  createHash("sha256")
    .update(JSON.stringify(canonical(x)))
    .digest("hex");
function historyRecords(manifest) {
  scopeSchema.parse({ ...manifest.scope, role: "transport_admin" });
  const { tenantId, branchId } = manifest.scope,
    base = `tenants/${tenantId}/branches/${branchId}`,
    result = [];
  for (const row of manifest.trips) {
    if (!Array.isArray(row.attendance) || row.attendance.length > 200)
      throw Error(
        "History attendance must contain at most 200 students per trip",
      );
    const tripId = `legacy_${id.parse(row.legacyTripId)}`;
    if (
      !["pickup", "drop"].includes(row.type) ||
      row.status !== "completed" ||
      !Number.isFinite(Date.parse(row.startedAt)) ||
      Date.parse(row.completedAt) < Date.parse(row.startedAt) ||
      !Number.isFinite(Date.parse(row.completedAt))
    )
      throw Error(
        "Completed, timed history only; active/ambiguous trips require manual resolution",
      );
    for (const field of ["busId", "driverId", "routeId"]) id.parse(row[field]);
    const attendance = row.attendance.map((a) => {
      const m = manifest.students[a.legacyStudentId];
      if (
        !m ||
        !Array.isArray(m.guardianUids) ||
        !["not_boarded", "boarded", "deboarded", "absent"].includes(a.status)
      )
        throw Error("Verified ERP identity/attendance mapping required");
      id.parse(m.studentId);
      id.parse(a.stopId);
      if (m.guardianUids.some((uid) => typeof uid !== "string" || !uid))
        throw Error("Invalid guardian mapping");
      return {
        tenantId,
        branchId,
        tripId,
        studentId: m.studentId,
        studentName: m.displayName,
        guardianUids: m.guardianUids,
        driverId: row.driverId,
        stopId: a.stopId,
        status: a.status,
        boardedAt: a.boardedAt ?? null,
        deboardedAt: a.deboardedAt ?? null,
        photoUrl: null,
      };
    });
    const guardians = [...new Set(attendance.flatMap((a) => a.guardianUids))];
    const summary = row.summary ?? {};
    if (
      ["distanceMeters", "durationSeconds"].some(
        (k) => !Number.isFinite(summary[k]) || summary[k] < 0,
      )
    )
      throw Error("Reviewed numeric distance/duration required");
    const trip = {
      tenantId,
      branchId,
      schoolId: branchId,
      tripId,
      busId: row.busId,
      driverId: row.driverId,
      routeId: row.routeId,
      type: row.type,
      status: "completed",
      startedAt: row.startedAt,
      completedAt: row.completedAt,
      guardianUids: guardians,
      studentIds: attendance.map((a) => a.studentId),
      stops: [],
      polyline: [],
      stopStates: {},
      summary: {
        distanceMeters: summary.distanceMeters,
        durationSeconds: summary.durationSeconds,
      },
      migratedHistory: true,
      historyProvenance: {
        sourceId: row.legacyTripId,
        mappingVersion: manifest.mappingVersion,
      },
    };
    result.push({ path: `${base}/trips/${tripId}`, data: trip });
    for (const a of attendance)
      result.push({
        path: `${base}/trips/${tripId}/attendance/${a.studentId}`,
        data: a,
      });
  }
  if (new Set(result.map((r) => r.path)).size !== result.length)
    throw Error("Duplicate history destination");
  return result;
}
async function migrateHistory(manifest, apply = false) {
  assertEmulators();
  const app = getApps()[0] ?? initializeApp({ projectId: "demo-stopiq" }),
    db = getFirestore(app, "transport");
  const records = historyRecords(manifest),
    runId = hash(records).slice(0, 24),
    counts = { trips: 0, attendance: 0, create: 0, unchanged: 0, conflict: 0 };
  for (const r of records) {
    const old = await db.doc(r.path).get();
    counts[r.path.includes("/attendance/") ? "attendance" : "trips"]++;
    counts[
      !old.exists
        ? "create"
        : hash(old.data()) === hash(r.data)
          ? "unchanged"
          : "conflict"
    ]++;
  }
  if (counts.conflict) throw Error("History destination conflict; no writes");
  if (apply)
    for (const r of records)
      await db.runTransaction(async (tx) => {
        const ref = db.doc(r.path),
          old = await tx.get(ref);
        if (old.exists) {
          if (hash(old.data()) !== hash(r.data))
            throw Error("History changed during apply");
          return;
        }
        tx.create(ref, r.data);
        tx.set(db.doc(`_historyMigrations/${runId}/records/${hash(r.path)}`), {
          path: r.path,
          hash: hash(r.data),
        });
      });
  return { runId, mode: apply ? "apply" : "dry-run", counts };
}
async function rollbackHistory(runId) {
  assertEmulators();
  if (!/^[a-f0-9]{24}$/.test(runId)) throw Error("Invalid journal");
  const db = getFirestore("transport");
  let deleted = 0,
    changed = 0;
  const groups = new Map();
  for (const journal of (
    await db.collection(`_historyMigrations/${runId}/records`).get()
  ).docs) {
    const tripPath = journal.data().path.split("/attendance/")[0];
    if (!groups.has(tripPath)) groups.set(tripPath, []);
    groups.get(tripPath).push(journal);
  }
  for (const [tripPath, journals] of groups) {
    const result = await db.runTransaction(async (tx) => {
      const records = journals.map((j) => j.data());
      const current = await tx.getAll(...records.map((r) => db.doc(r.path)));
      const attendance = await tx.get(db.collection(`${tripPath}/attendance`));
      const knownPaths = new Set(records.map((r) => r.path));
      if (
        current.some(
          (doc, i) => doc.exists && hash(doc.data()) !== records[i].hash,
        ) ||
        attendance.docs.some((doc) => !knownPaths.has(doc.ref.path))
      )
        return "changed";
      for (const journal of journals) {
        tx.delete(db.doc(journal.data().path));
        tx.delete(journal.ref);
      }
      return "deleted";
    });
    if (result === "deleted") deleted += journals.length;
    else changed += journals.length;
  }
  return { deleted, changed };
}
module.exports = { historyRecords, migrateHistory, rollbackHistory };
if (require.main === module) {
  const task = async () => {
    assertEmulators();
    if (!getApps().length) initializeApp({ projectId: "demo-stopiq" });
    return process.argv[2] === "--rollback"
      ? rollbackHistory(process.argv[3])
      : migrateHistory(
          JSON.parse(fs.readFileSync(process.argv[2], "utf8")),
          process.argv.includes("--apply"),
        );
  };
  task()
    .then((x) => {
      console.log(JSON.stringify(x, null, 2));
      process.exit(0);
    })
    .catch((e) => {
      console.error(e.message);
      process.exit(1);
    });
}
