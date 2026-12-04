// Explicit JSON export -> named transport emulator migration. Dry-run by default.
// Input format and cutover requirements are documented in docs/M1_RUNBOOK.md.
const fs = require("node:fs");
const { assertEmulators } = require("./seed.cjs");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { normalizeStops, scopeSchema, id } = require("../lib/transport");
function transform(input) {
  const { tenantId, branchId, schoolId, records, studentMap } = input;
  scopeSchema.parse({ tenantId, branchId, role: "transport_admin" });
  if (!schoolId || !Array.isArray(records) || !studentMap)
    throw Error("Explicit school and ERP student mappings are required");
  const prefix = `schools/${schoolId}/`,
    target = `tenants/${tenantId}/branches/${branchId}/`;
  const result = [];
  for (const { path, data } of records) {
    if (!path.startsWith(prefix))
      throw Error(`Unexpected source path: ${path}`);
    const relative = path.slice(prefix.length),
      parts = relative.split("/");
    if (
      parts.length !== 2 ||
      !["buses", "routes", "students", "config"].includes(parts[0])
    )
      throw Error(
        `Manual review needed for ${path}; legacy trips are not safely tenant scoped`,
      );
    let next = { ...data, tenantId, branchId, schoolId: branchId };
    let destination = target + relative;
    if (parts[0] === "buses") {
      if (
        data.activeTripId ||
        (data.status &&
          !["offline", "active", "maintenance"].includes(data.status))
      )
        throw Error("End all trips before migration");
      for (const key of [
        "currentLat",
        "currentLng",
        "lastWrittenAt",
        "lastHeartbeatAt",
      ])
        delete next[key];
      next.activeTripId = null;
      next.status = "offline";
      next.guardianUids = [];
    }
    if (parts[0] === "routes") {
      next.stops = normalizeStops(data.stops, parts[1]);
      next.guardianUids = [];
    }
    if (parts[0] === "students") {
      const mapping = studentMap[parts[1]];
      if (
        !mapping?.studentId ||
        !mapping.guardianUids?.length ||
        !mapping.driverId ||
        !mapping.routeId
      )
        throw Error(`Verified ERP mapping missing for ${path}`);
      id.parse(mapping.studentId);
      id.parse(mapping.driverId);
      id.parse(mapping.routeId);
      next = {
        ...next,
        ...mapping,
        tenantId,
        branchId,
        source: "erp-verified-migration",
      };
      next.parentId = mapping.guardianUids[0];
      destination = target + "students/" + mapping.studentId;
    }
    result.push({ path: destination, data: next });
  }
  for (const record of result.filter((r) => r.path.includes("/students/"))) {
    for (const resource of result.filter(
      (r) =>
        r.path === target + "buses/" + record.data.busId ||
        r.path === target + "routes/" + record.data.routeId,
    ))
      resource.data.guardianUids = [
        ...new Set([
          ...resource.data.guardianUids,
          ...record.data.guardianUids,
        ]),
      ];
  }
  return result;
}
module.exports = { transform };
async function main() {
  const input = JSON.parse(fs.readFileSync(process.argv[2], "utf8")),
    records = transform(input);
  console.log(
    `Validated ${records.length} records for transport. ${process.argv.includes("--apply") ? "Applying to emulator" : "Dry run only"}.`,
  );
  if (!process.argv.includes("--apply")) return;
  assertEmulators();
  initializeApp({ projectId: "demo-stopiq" });
  const db = getFirestore("transport");
  for (const record of records) {
    await db.runTransaction(async (tx) => {
      const ref = db.doc(record.path);
      if ((await tx.get(ref)).exists)
        throw Error(`Refusing overwrite: ${record.path}`);
      tx.create(ref, record.data);
    });
  }
}
if (require.main === module)
  main()
    .then(() => process.exit(0))
    .catch((e) => {
      console.error(e.message);
      process.exit(1);
    });
