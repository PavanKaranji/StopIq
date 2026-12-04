const { test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const { seed } = require("../scripts/seed.cjs");
const { scopeFor, TransportService } = require("../lib/transport");
const {
  transportClaims,
  withTransportClaims,
  withoutTransportClaims,
} = require("../lib/claims");
const { liveSendingAllowed } = require("../lib/readiness/controls");
const { systemHealth } = require("../lib/readiness/health");
const { verifyErpContract } = require("../lib/erp/contract");
const {
  EmulatorErpGateway,
  DataConnectErpGateway,
} = require("../lib/erp/gateway");
const {
  historyRecords,
  migrateHistory,
  rollbackHistory,
} = require("../scripts/history-migration.cjs");
const { NotificationService } = require("../lib/notifications/service");
const { initializeApp, deleteApp } = require("firebase/app");
const {
  getFirestore,
  connectFirestoreEmulator,
  doc,
  getDoc,
} = require("firebase/firestore");
const {
  getDatabase,
  connectDatabaseEmulator,
  ref,
  update,
  set,
} = require("firebase/database");
const { assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
let state;
const apps = [];
const scope = { tenantId: "tenantA", branchId: "branchA" },
  admin = { ...scope, uid: "adminA", role: "transport_admin" };
before(async () => {
  state = await seed();
});
after(async () => {
  await Promise.all(apps.map(deleteApp));
  await state.app.delete();
});
function client(uid, transport) {
  const app = initializeApp(
    {
      projectId: "demo-stopiq",
      apiKey: "fake",
      appId: "m6",
      databaseURL: "http://127.0.0.1:9000?ns=demo-stopiq-default-rtdb",
    },
    `m6_${apps.length}`,
  );
  apps.push(app);
  const db = getFirestore(app, "transport"),
    rt = getDatabase(app),
    token = { sub: uid, role: "erp_teacher", transport };
  connectFirestoreEmulator(db, "127.0.0.1", 8080, { mockUserToken: token });
  connectDatabaseEmulator(rt, "127.0.0.1", 9000, { mockUserToken: token });
  return { db, rt };
}
test("M6 transport claims preserve ERP roles and reject malformed namespace fallback", () => {
  const host = {
    role: "teacher",
    tenantId: "hostTenant",
    erpPermission: ["staff"],
  };
  const claims = withTransportClaims(host, { ...scope, role: "driver" });
  assert.deepEqual(withoutTransportClaims(claims), { ...host, transport: {} });
  const revokedHostDriver = withoutTransportClaims(
    withTransportClaims(
      { role: "driver", tenantId: "erp" },
      { ...scope, role: "driver" },
    ),
  );
  assert.equal(revokedHostDriver.role, "driver");
  assert.deepEqual(transportClaims(revokedHostDriver), {});
  assert.equal(scopeFor({ uid: "d", token: claims }).role, "driver");
  assert.deepEqual(
    transportClaims({ ...scope, role: "driver", transport: null }),
    {},
  );
  assert.throws(() =>
    scopeFor({
      uid: "d",
      token: { ...scope, role: "driver", transport: null },
    }),
  );
});
test("M6 live-send gate requires tenant lease AND global flag; emulator is always dry", () => {
  const now = 100000,
    config = { notificationMode: "live", liveUntil: now + 60000 },
    env = { NOTIFICATIONS_DRY_RUN: "false" };
  assert.equal(liveSendingAllowed(config, now, env), true);
  for (const c of [
    undefined,
    { notificationMode: "dry_run" },
    { ...config, liveUntil: now - 1 },
    { ...config, liveUntil: now + 86400001 },
  ])
    assert.equal(liveSendingAllowed(c, now, env), false);
  assert.equal(
    liveSendingAllowed(config, now, {
      ...env,
      FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080",
    }),
    false,
  );
  assert.equal(liveSendingAllowed(config, now, {}), false);
});
test("M6 common ERP contract proves mock and Data Connect adapter parity, rejects orphan/foreign responses", async () => {
  const mock = new EmulatorErpGateway(state.db),
    fixture = await verifyErpContract(mock, scope);
  const expected = {
    studentIds: fixture.students.map((s) => s.studentId),
    guardianUids: Object.fromEntries(
      await Promise.all(
        fixture.students.map(async (s) => [
          s.studentId,
          await mock.getGuardiansForStudent(scope, s.studentId),
        ]),
      ),
    ),
  };
  const dc = new DataConnectErpGateway({
    execute: async (name, v) => {
      if (name === "StopIQGetBranch")
        return { branch: await mock.getBranch(vScope(v)) };
      if (name === "StopIQGetClassList")
        return { classes: await mock.getClassList(vScope(v)) };
      if (name === "StopIQGetGuardiansForStudent")
        return {
          guardians: (
            await mock.getGuardiansForStudent(vScope(v), v.studentId)
          ).map((uid) => ({ uid })),
        };
      const page = await mock.getStudentsByBranch(
        vScope(v),
        v.afterStudentId || undefined,
      );
      return {
        students: page.students.map(({ transport, ...s }) => s),
        studentTransports: page.students
          .filter((s) => s.transport)
          .map((s) => ({ studentId: s.studentId, ...s.transport })),
      };
    },
  });
  assert.deepEqual(await verifyErpContract(dc, scope, expected), fixture);
  const bad = Object.create(mock);
  bad.getClassList = async () => [];
  await assert.rejects(verifyErpContract(bad, scope), /Orphan/);
  const foreign = Object.create(mock);
  foreign.getBranch = async () => ({ ...fixture.branch, tenantId: "foreign" });
  await assert.rejects(verifyErpContract(foreign, scope));
  function vScope(v) {
    return { tenantId: v.tenantId, branchId: v.branchId };
  }
});
test("M6 history dry-run/apply/replay/rollback is isolated and historical imports never emit pushes", async () => {
  const m = {
    scope: { tenantId: "historyTenant", branchId: "branch" },
    mappingVersion: "reviewed-v1",
    students: {
      oldChild: {
        studentId: "erpChild",
        displayName: "Synthetic",
        guardianUids: ["guardian"],
      },
    },
    trips: [
      {
        legacyTripId: "oldTrip",
        status: "completed",
        type: "pickup",
        busId: "bus",
        driverId: "driver",
        routeId: "route",
        startedAt: "2026-11-01T02:00:00Z",
        completedAt: "2026-11-01T03:00:00Z",
        summary: { distanceMeters: 10000, durationSeconds: 3600 },
        attendance: [
          { legacyStudentId: "oldChild", stopId: "stop", status: "deboarded" },
        ],
      },
    ],
  };
  const preview = await migrateHistory(m);
  assert.equal(preview.counts.create, 2);
  assert.equal(
    (await state.db.doc(historyRecords(m)[0].path).get()).exists,
    false,
  );
  await migrateHistory(m, true);
  assert.equal((await migrateHistory(m, true)).counts.unchanged, 2);
  const n = new NotificationService(state.db, state.rt);
  await n.tripChanged(undefined, historyRecords(m)[0].data);
  assert.equal(
    (
      await state.db
        .collection("tenants/historyTenant/branches/branch/notificationEvents")
        .get()
    ).size,
    0,
  );
  assert.deepEqual(await rollbackHistory(preview.runId), {
    deleted: 2,
    changed: 0,
  });
  assert.equal((await migrateHistory(m)).counts.create, 2);
  await migrateHistory(m, true);
  const records = historyRecords(m);
  await state.db.doc(records[1].path).update({ status: "absent" });
  assert.deepEqual(await rollbackHistory(preview.runId), {
    deleted: 0,
    changed: 2,
  });
  assert.equal((await state.db.doc(records[0].path).get()).exists, true);
  await state.db.doc(records[1].path).set(records[1].data);
  const added = state.db.doc(`${records[0].path}/attendance/newStudent`);
  await added.set({ status: "boarded" });
  assert.deepEqual(await rollbackHistory(preview.runId), {
    deleted: 0,
    changed: 2,
  });
  await added.delete();
  assert.deepEqual(await rollbackHistory(preview.runId), {
    deleted: 2,
    changed: 0,
  });
  assert.throws(() =>
    historyRecords({ ...m, trips: [{ ...m.trips[0], status: "in_progress" }] }),
  );
});
test("M6 nested-claim rules deny foreign parents, wrong drivers, sequence alias/replay and revoked driver", async () => {
  const d = { ...scope, uid: "driver1", role: "driver" },
    service = new TransportService(state.db, state.rt),
    trip = await service.start(d, {
      busId: "bus1",
      type: "pickup",
      commandId: "m6_abuse",
    }),
    root = `liveTrips/tenantA/${trip.tripId}`;
  const driver = client("driver1", { ...scope, role: "driver" }),
    wrong = client("driver2", { ...scope, role: "driver" }),
    foreign = client("parent1", {
      ...scope,
      tenantId: "otherTenant",
      role: "parent",
    }),
    parent = client("parent1", { ...scope, role: "parent" });
  const p = {
    ...scope,
    tripId: trip.tripId,
    pointId: "m6_point_1",
    seq: 1,
    capturedAt: Date.now(),
    ts: Date.now(),
    lat: 13,
    lng: 77,
    speed: 8,
    heading: 90,
    accuracy: 5,
    status: "en_route",
  };
  await assertFails(
    set(ref(driver.rt, root + "/position"), { ...p, seq: null }),
  );
  await assertFails(
    update(ref(wrong.rt, root), { position: p, [`points/${p.pointId}`]: p }),
  );
  await assertSucceeds(
    update(ref(driver.rt, root), { position: p, [`points/${p.pointId}`]: p }),
  );
  await assertSucceeds(
    getDoc(
      doc(parent.db, `tenants/tenantA/branches/branchA/trips/${trip.tripId}`),
    ),
  );
  await assertFails(
    getDoc(
      doc(foreign.db, `tenants/tenantA/branches/branchA/trips/${trip.tripId}`),
    ),
  );
  const forged = { ...p, pointId: "alias", lat: 14 };
  await assertFails(
    update(ref(driver.rt, root), { position: forged, "points/alias": forged }),
  );
  const next = { ...p, pointId: "m6_point_2", seq: 2 };
  await assertSucceeds(
    update(ref(driver.rt, root), { position: next, "points/m6_point_2": next }),
  );
  await assertFails(
    update(ref(driver.rt, root), { position: p, [`points/${p.pointId}`]: p }),
  );
  await state.rt.ref("driverAccess/driver1").set({ active: false });
  await assertFails(
    update(ref(driver.rt, root), { position: next, "points/m6_point_2": next }),
  );
  await state.rt.ref("driverAccess/driver1").remove();
  await service.end(d, trip.tripId);
});
test("M6 bounded admin health exposes sync/backlog/stale counts and denies parents", async () => {
  const base = "tenants/tenantA/branches/branchA";
  await state.db.doc(base + "/systemHealth/sync").set({ lastSyncAt: 123 });
  await state.db
    .doc(base + "/notificationEvents/health/deliveries/one")
    .set({ ...scope, status: "pending", createdAt: Date.now() - 120000 });
  const health = await systemHealth(state.db, state.rt, admin);
  assert.equal(health.lastSyncAt, 123);
  assert.equal(health.backlog, 1);
  assert.ok(health.oldestBacklogSeconds >= 120);
  assert.equal(health.truncated, false);
  await assert.rejects(
    systemHealth(state.db, state.rt, { ...admin, role: "parent" }),
  );
  await state.db.recursiveDelete(
    state.db.doc(base + "/notificationEvents/health"),
  );
});

test("M6 merge-kit relationship preflight rejects cross-branch and orphan assignments", async () => {
  const { checkRelationships } =
    await import("../../integrations/vidyanexus/relationship-checks.mjs");
  const scoped = { tenantId: "t", branchId: "b" },
    link = {
      ...scoped,
      studentId: "s",
      routeId: "r",
      pickupStopId: "p",
      dropStopId: "p",
      academicYearId: "y",
      status: "active",
    };
  const fixture = {
    branches: [scoped],
    students: [{ ...scoped, studentId: "s", classId: "c" }],
    classes: [{ ...scoped, classId: "c" }],
    guardians: [{ ...scoped, studentId: "s", uid: "g" }],
    links: [link],
    routes: [{ ...scoped, routeId: "r", stopIds: ["p"] }],
    academicYears: [{ ...scoped, academicYearId: "y" }],
  };
  assert.deepEqual(checkRelationships(fixture), []);
  assert.ok(
    checkRelationships({
      ...fixture,
      links: [{ ...link, branchId: "foreign" }],
    }).some((i) => i.code === "student_outside_branch"),
  );
  assert.ok(
    checkRelationships({ ...fixture, links: [link, link] }).some(
      (i) => i.code === "duplicate_assignment",
    ),
  );
  assert.ok(
    checkRelationships({
      ...fixture,
      links: [{ ...link, dropStopId: "missing" }],
    }).some((i) => i.code === "route_stop_mismatch"),
  );
});
test("M6 host claim extension invokes trusted guard and preserves unrelated role/permissions", async () => {
  const ts = require("typescript"),
    fs = require("node:fs"),
    vm = require("node:vm");
  const text = fs.readFileSync(
    require("node:path").resolve(
      __dirname,
      "../../integrations/vidyanexus/claims/transport-claims.ts",
    ),
    "utf8",
  );
  const output = ts.transpileModule(text, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
    },
  }).outputText;
  const context = { exports: {}, TextEncoder };
  vm.runInNewContext(output, context);
  const old = {
    role: "teacher",
    tenantId: "erp_t",
    permissions: ["attendance"],
  };
  let writes = 0;
  await context.exports.grantTransportAccess(
    "host_uid",
    async (uid) => {
      assert.equal(uid, "host_uid");
      return { ...scope, role: "driver" };
    },
    {
      getUser: async () => ({ customClaims: old }),
      setCustomUserClaims: async (uid, claims) => {
        writes++;
        assert.equal(claims.role, "teacher");
        assert.equal(claims.tenantId, "erp_t");
        assert.equal(claims.transport.role, "driver");
      },
    },
  );
  assert.equal(writes, 1);
  await assert.rejects(
    context.exports.grantTransportAccess(
      "host_uid",
      async () => {
        throw Error("Host guard denied");
      },
      {
        getUser: async () => {
          throw Error("Must not read");
        },
        setCustomUserClaims: async () => {
          writes++;
        },
      },
    ),
    /Host guard denied/,
  );
  assert.equal(writes, 1);
});

if (process.env.STOPIQ_STRICT_RULES === "true")
  test("M6 strict host rules reject flat ERP driver claims and null namespace", async () => {
    for (const extra of [{}, { transport: null }]) {
      const app = initializeApp(
        { projectId: "demo-stopiq", apiKey: "fake", appId: "strict" },
        `strict_${apps.length}`,
      );
      apps.push(app);
      const db = getFirestore(app, "transport");
      connectFirestoreEmulator(db, "127.0.0.1", 8080, {
        mockUserToken: { sub: "driver1", ...scope, role: "driver", ...extra },
      });
      await assertFails(
        getDoc(doc(db, "tenants/tenantA/branches/branchA/buses/bus1")),
      );
    }
    const previous = process.env.STOPIQ_REQUIRE_NAMESPACED_CLAIMS;
    try {
      process.env.STOPIQ_REQUIRE_NAMESPACED_CLAIMS = "true";
      assert.throws(() =>
        scopeFor({ uid: "driver1", token: { ...scope, role: "driver" } }),
      );
    } finally {
      if (previous === undefined)
        delete process.env.STOPIQ_REQUIRE_NAMESPACED_CLAIMS;
      else process.env.STOPIQ_REQUIRE_NAMESPACED_CLAIMS = previous;
    }
  });
