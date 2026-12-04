// Emulator-only default -> transport copy. Sources are never modified.
const { createHash } = require("node:crypto");
const fs = require("node:fs");
const { getApps, initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { assertEmulators } = require("./seed.cjs");
const { transform } = require("./migrate.cjs");
const canonical = (value) =>
  Array.isArray(value)
    ? value.map(canonical)
    : value && typeof value === "object"
      ? Object.fromEntries(
          Object.keys(value)
            .sort()
            .map((k) => [k, canonical(value[k])]),
        )
      : value;
const hash = (value) =>
  createHash("sha256")
    .update(JSON.stringify(canonical(value)))
    .digest("hex");
function databases() {
  assertEmulators();
  const app = getApps()[0] || initializeApp({ projectId: "demo-stopiq" });
  return {
    source: getFirestore(app, "(default)"),
    target: getFirestore(app, "transport"),
  };
}
async function planMigration(manifest) {
  const { source, target } = databases();
  const unmappedRoots = (await source.listCollections()).filter(
    (collection) => collection.id !== "schools",
  );
  if (unmappedRoots.length)
    throw Error(
      `Unmapped default-root collections: ${unmappedRoots.map((c) => c.id).join(", ")}; supply an explicit historical mapping before migration`,
    );
  if (!Array.isArray(manifest.branches) || !manifest.branches.length)
    throw Error("Explicit branch mappings required");
  const plan = [],
    paths = new Set();
  for (const mapping of manifest.branches) {
    if (!/^[A-Za-z0-9_-]+$/.test(mapping.schoolId))
      throw Error("Invalid source school ID");
    const ref = source.doc(`schools/${mapping.schoolId}`),
      records = [];
    for (const collection of await ref.listCollections()) {
      if (!["buses", "routes", "students", "config"].includes(collection.id))
        throw Error(
          `Unmapped legacy collection ${collection.path}; archive/map it before migration`,
        );
      for (const document of (await collection.get()).docs) {
        if ((await document.ref.listCollections()).length)
          throw Error(`Unmapped nested data at ${document.ref.path}`);
        records.push({ path: document.ref.path, data: document.data() });
      }
    }
    if (!records.length) throw Error(`Empty source school ${mapping.schoolId}`);
    for (const record of transform({ ...mapping, records })) {
      if (paths.has(record.path))
        throw Error(`Duplicate destination ${record.path}`);
      paths.add(record.path);
      const existing = await target.doc(record.path).get();
      plan.push({
        ...record,
        hash: hash(record.data),
        collection: record.path.split("/").at(-2),
        state: !existing.exists
          ? "create"
          : hash(existing.data()) === hash(record.data)
            ? "unchanged"
            : "conflict",
      });
    }
  }
  const counts = {};
  for (const record of plan) {
    const c = (counts[record.collection] ??= {
      source: 0,
      create: 0,
      unchanged: 0,
      conflict: 0,
    });
    c.source++;
    c[record.state]++;
  }
  return {
    plan,
    counts,
    runId: hash(plan.map((r) => [r.path, r.hash])).slice(0, 24),
  };
}
async function migrate(manifest, { apply = false } = {}) {
  const { plan, counts, runId } = await planMigration(manifest);
  if (plan.some((r) => r.state === "conflict"))
    throw Error(
      `Destination conflict; no data overwritten. Counts: ${JSON.stringify(counts)}`,
    );
  if (apply) {
    const { target } = databases();
    for (const record of plan) {
      await target.runTransaction(async (tx) => {
        const ref = target.doc(record.path),
          existing = await tx.get(ref);
        if (existing.exists) {
          if (hash(existing.data()) !== record.hash)
            throw Error(`Destination changed: ${record.path}`);
          return;
        }
        tx.create(ref, record.data);
        tx.set(
          target.doc(`_migrations/${runId}/records/${hash(record.path)}`),
          { path: record.path, hash: record.hash },
        );
      });
    }
    await target.doc(`_migrations/${runId}`).set({
      runId,
      counts,
      status: "completed",
      sourceDatabase: "(default)",
      targetDatabase: "transport",
    });
  }
  return { mode: apply ? "apply" : "dry-run", runId, counts };
}
async function rollback(runId) {
  if (!/^[a-f0-9]{24}$/.test(runId)) throw Error("Invalid migration run ID");
  const { target } = databases();
  let deleted = 0,
    changed = 0;
  const records = await target.collection(`_migrations/${runId}/records`).get();
  for (const record of records.docs) {
    const outcome = await target.runTransaction(async (tx) => {
      const journal = record.data(),
        ref = target.doc(journal.path),
        current = await tx.get(ref);
      if (!current.exists) {
        tx.delete(record.ref);
        return "absent";
      }
      if (hash(current.data()) !== journal.hash) {
        return "changed";
      }
      tx.delete(ref);
      tx.delete(record.ref);
      return "deleted";
    });
    if (outcome === "deleted") deleted++;
    if (outcome === "changed") changed++;
  }
  await target.doc(`_migrations/${runId}`).set(
    {
      status: changed ? "rollback_conflicts" : "rolled_back",
      deleted,
      changed,
    },
    { merge: true },
  );
  return { deleted, changed };
}
module.exports = { migrate, planMigration, rollback };
if (require.main === module)
  (async () => {
    const result =
      process.argv[2] === "--rollback"
        ? await rollback(process.argv[3])
        : await migrate(JSON.parse(fs.readFileSync(process.argv[2], "utf8")), {
            apply: process.argv.includes("--apply"),
          });
    console.log(JSON.stringify(result, null, 2));
  })()
    .then(() => process.exit(0))
    .catch((e) => {
      console.error(e.message);
      process.exit(1);
    });
