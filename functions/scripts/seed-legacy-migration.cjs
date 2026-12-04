// Copy ONLY known emulator fixtures into the default DB for migration rehearsal.
const { getFirestore } = require("firebase-admin/firestore");
const { assertEmulators, seed } = require("./seed.cjs");
async function seedLegacy(app) {
  assertEmulators();
  const from = getFirestore(app, "transport"),
    to = getFirestore(app, "(default)");
  const branches = [];
  for (const branchId of ["branchA", "branchB"]) {
    const schoolId = `legacy_${branchId}`,
      studentMap = {};
    for (const name of ["buses", "routes", "students", "config"]) {
      const documents = await from
        .collection(`tenants/tenantA/branches/${branchId}/${name}`)
        .get();
      for (const document of documents.docs) {
      if(name==='buses' && !['bus1','bus2','bus3'].includes(document.id))continue;
      if(name==='routes' && !['route1','route2','route3'].includes(document.id))continue;
        const data = document.data();
        delete data.syncHash;
        delete data.syncedAt;
        if (name === "students")
          studentMap[document.id] = {
            studentId: document.id,
            guardianUids: data.guardianUids,
            driverId: data.driverId,
            routeId: data.routeId,
          };
        await to.doc(`schools/${schoolId}/${name}/${document.id}`).set(data);
      }
    }
    branches.push({
      schoolId,
      tenantId: "migrationTenant",
      branchId,
      studentMap,
    });
  }
  return { branches };
}
module.exports = { seedLegacy };
if (require.main === module)
  seed()
    .then(async ({ app }) => {
      const manifest = await seedLegacy(app);
      require("node:fs").writeFileSync(
        process.argv[2] || "/tmp/stopiq-migration-manifest.json",
        JSON.stringify(manifest, null, 2),
      );
      console.log(
        "Seeded default emulator; wrote reviewed synthetic mapping manifest.",
      );
      process.exit(0);
    })
    .catch((e) => {
      console.error(e);
      process.exit(1);
    });
