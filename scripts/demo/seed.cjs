const {
  fs,
  path,
  root,
  config,
  ports,
  uid,
  tenantId,
  branches,
  password,
  save,
  read,
  base,
  json,
  credentials,
  until,
} = require("./common.cjs");
const { createRequire } = require("node:module");
function services(c) {
  const erp = createRequire(path.join(c.erp, "package.json")),
    fb = createRequire(path.join(root, "functions/package.json"));
  const { Pool } = erp("pg");
  const pool = new Pool({
    host: "127.0.0.1",
    port: ports.postgres,
    user: "stopiq_demo",
    database: "stopiq_demo",
    ssl: false,
  });
  return { erp, fb, pool };
}
function firebase(fb) {
  const { initializeApp, getApps } = fb("firebase-admin/app");
  const app =
    getApps()[0] ??
    initializeApp({
      projectId: "demo-stopiq",
      databaseURL: "http://127.0.0.1:9000?ns=demo-stopiq-default-rtdb",
    });
  return {
    app,
    db: fb("firebase-admin/firestore").getFirestore("transport"),
    rt: fb("firebase-admin/database").getDatabase(),
  };
}
const api = "http://127.0.0.1:4100";
async function login(email, client = "web") {
  return json(
    api + "/auth/login",
    { email, password },
    { "x-vidya-client": client },
  );
}
async function bootstrap(c) {
  const { pool, erp } = services(c);
  try {
    for (const f of fs
      .readdirSync(path.join(c.erp, "server/neon-api/migrations"))
      .filter((n) => /^\d.*\.sql$/.test(n))
      .sort())
      await pool.query(
        fs.readFileSync(
          path.join(c.erp, "server/neon-api/migrations", f),
          "utf8",
        ),
      );
    const hash = await require(
      path.join(c.erp, "server/neon-api/src/passwords"),
    ).hashPassword(password);
    await pool.query("INSERT INTO organizations(id,name) VALUES($1,$2)", [
      tenantId,
      "StopIQ Synthetic School",
    ]);
    for (const [i, branchId] of branches.entries()) {
      await pool.query(
        "INSERT INTO branches(id,organization_id,name) VALUES($1,$2,$3)",
        [branchId, tenantId, ["North Demo Campus", "South Demo Campus"][i]],
      );
      await pool.query(
        "INSERT INTO users(id,organization_id,branch_id,name,email,role,password_hash) VALUES($1,$2,$3,$4,$5,$6,$7)",
        [
          uid(10 + i),
          tenantId,
          branchId,
          `Demo Branch Admin ${i + 1}`,
          `branch${i + 1}@demo.stopiq.test`,
          "principal",
          hash,
        ],
      );
    }
    // Only root/bootstrap identities and local service credentials bypass the HTTP UI.
    const core = require(path.join(c.erp, "server/neon-api/src/stopiq/core"));
    await pool.query(
      "INSERT INTO stopiq_service_credentials(key_id,principal_id,secret_hash,capabilities,not_before,expires_at,created_by) VALUES('b4-synthetic',$1,$2,$3,now(),now()+interval '1 day',$1)",
      [
        uid(10),
        core.hash(c.serviceSecret),
        [
          "transport.read",
          "transport.assignment.write",
          "transport.identity.read",
        ],
      ],
    );

    console.log("Fresh local schema and bootstrap principals ready");
  } finally {
    await pool.end();
  }
}
async function seed(c) {
  const { pool, fb } = services(c),
    { app, db } = firebase(fb);
  try {
    const accounts = {
      tenantId,
      branches: [],
      drivers: [],
      parents: [],
      students: [],
      routes: [],
      password,
    };
    for (const [b, branchId] of branches.entries()) {
      const s = { tenantId, branchId },
        session = await login(`branch${b + 1}@demo.stopiq.test`),
        headers = { authorization: `Bearer ${session.accessToken}` };
      const mutate = async (operation, input) => {
        const r = await json(
          api + "/api/guarded-mutation",
          { operation, input },
          headers,
        );
        return Object.values(r.data)[0].id;
      };
      const year = await mutate("CreateAcademicYear", {
        branchId,
        name: "Demo academic year",
        startDate: "2026-04-01",
        endDate: "2027-03-31",
        isActive: true,
      });
      const classId = await mutate("CreateClass", {
        academicYearId: year,
        grade: 4,
        section: "A",
      });
      const adminEmail = `transport${b + 1}@demo.stopiq.test`,
        admin = await mutate("CreateUser", {
          branchId,
          name: `Demo Transport Admin ${b + 1}`,
          email: adminEmail,
          role: "administrator",
        });
      const parents = [];
      for (let n = 0; n < (b === 0 ? 6 : 3); n++) {
        const email = `parent${b === 0 ? n + 1 : n + 7}@demo.stopiq.test`,
          id = await mutate("CreateUser", {
            branchId,
            name: `Demo Parent ${b === 0 ? n + 1 : n + 7}`,
            email,
            role: "parent",
          });
        parents.push(id);
        accounts.parents.push({ subject: id, uid: `vn_${id}`, email, ...s });
      }
      const hash = await require(
        path.join(c.erp, "server/neon-api/src/passwords"),
      ).hashPassword(password);
      // Offline password setup for synthetic accounts only: no Resend email, no real credential.
      await pool.query(
        "UPDATE users SET password_hash=$1,requires_password_setup=false,password_reset_required=false WHERE id=ANY($2::uuid[])",
        [hash, [admin, ...parents]],
      );
      const branch = {
        ...s,
        year,
        classId,
        admin,
        adminEmail,
        branchAdmin: uid(10 + b),
        branchAdminEmail: `branch${b + 1}@demo.stopiq.test`,
      };
      accounts.branches.push(branch);
      for (let i = 0; i < (b === 0 ? 26 : 14); i++) {
        const n = accounts.students.length + 1,
          studentId = await mutate("CreateStudent", {
            classId,
            parentId: parents[i % parents.length],
            name: `Demo Student ${String(n).padStart(2, "0")}`,
            admissionNumber: `DEMO-${n}`,
          });
        accounts.students.push({
          ...s,
          studentId,
          parent: parents[i % parents.length],
          routeId: b === 0 ? (i < 13 ? "route1" : "route2") : "route3",
          stopId: `stop${(i % 2) + 1}`,
          academicYearId: year,
        });
      }
      await pool.query("SELECT stopiq_enroll_branch($1,$2)", [
        tenantId,
        branchId,
      ]);
      await pool.query(
        "INSERT INTO stopiq_credential_scopes VALUES('b4-synthetic',$1,$2)",
        [tenantId, branchId],
      );
      await db
        .doc(`erpSyncScopes/${tenantId}_${branchId}`)
        .set({ ...s, enabled: true });
    }
    await pool.query("UPDATE stopiq_access_control SET access_enabled=true");
    await pool.query("SELECT stopiq_enable_capture()");
    for (const branch of accounts.branches) {
      const session = await login(branch.branchAdminEmail),
        headers = { authorization: `Bearer ${session.accessToken}` };
      await json(
        api + base(branch) + "/access/grants",
        { subject: branch.admin, role: "transport_admin", active: true },
        headers,
      );
      for (const r of branch.branchId === branches[0] ? [1, 2] : [3]) {
        const phone = `+1555555010${r}`,
          driver = await json(
            api + base(branch) + "/access/drivers",
            { name: `Demo Driver ${r}`, phone },
            headers,
          );
        accounts.drivers.push({
          number: r,
          phone,
          code: "123456",
          subject: driver.subject,
          uid: `vn_${driver.subject}`,
          tenantId,
          branchId: branch.branchId,
        });
        const scope = {
            tenantId,
            branchId: branch.branchId,
            schoolId: branch.branchId,
          },
          routeId = `route${r}`,
          busId = `bus${r}`;
        const polyline = Array.from({ length: 61 }, (_, i) => ({
          lat: 13.01 + r * 0.01 + i * 0.0001,
          lng: 77.59 + i * 0.00004,
        }));
        const stops = [30, 60].map((i, n) => ({
          stopId: `stop${n + 1}`,
          name: `Demo Stop ${n + 1}`,
          sequence: n + 1,
          ...polyline[i],
          scheduledTime: "23:59",
        }));
        await db
          .doc(
            `tenants/${tenantId}/branches/${branch.branchId}/routes/${routeId}`,
          )
          .set({
            ...scope,
            routeId,
            name: `Demo Route ${r}`,
            driverId: `vn_${driver.subject}`,
            busId,
            routeSetupStatus: "active",
            stops,
            polyline,
            guardianUids: [],
            amDeparture: "08:00",
            pmDeparture: "16:00",
          });
        await db
          .doc(`tenants/${tenantId}/branches/${branch.branchId}/buses/${busId}`)
          .set({
            ...scope,
            busId,
            plateNumber: `DEMO-${r}`,
            capacity: 40,
            make: "Synthetic",
            model: "Local demo bus",
            driverId: `vn_${driver.subject}`,
            routeId,
            status: "offline",
            activeTripId: null,
            guardianUids: [],
          });
        await db
          .doc(
            `tenants/${tenantId}/branches/${branch.branchId}/drivers/vn_${driver.subject}`,
          )
          .set({
            ...scope,
            uid: `vn_${driver.subject}`,
            firstName: `Demo Driver ${r}`,
            phone,
            active: true,
          });
        for (const stop of stops)
          await pool.query(
            "INSERT INTO stopiq_route_stops(organization_id,branch_id,academic_year_id,route_id,stop_id,revision,reviewed_by) VALUES($1,$2,$3,$4,$5,1,$6)",
            [
              tenantId,
              branch.branchId,
              branch.year,
              routeId,
              stop.stopId,
              branch.branchAdmin,
            ],
          );
        accounts.routes.push({
          ...scope,
          routeId,
          busId,
          driverId: `vn_${driver.subject}`,
          stops,
          polyline,
        });
      }
      await db
        .doc(
          `tenants/${tenantId}/branches/${branch.branchId}/config/operations`,
        )
        .set({
          tenantId,
          branchId: branch.branchId,
          gpsRetentionDays: 90,
          retentionDryRun: true,
          officePhone: "+15555550199",
          driverContactMode: "masked",
          timeZone: "Asia/Kolkata",
        });
      const links = accounts.students
        .filter((s) => s.branchId === branch.branchId)
        .map((s) => ({
          studentId: s.studentId,
          academicYearId: s.academicYearId,
          routeId: s.routeId,
          pickupStopId: s.stopId,
          dropStopId: s.stopId,
          status: "active",
        }));
      await json(
        api + base(branch) + "/transport-assignments",
        { links },
        { ...credentials(c), "idempotency-key": `b4-seed-${branch.branchId}` },
      );
    }
    // B5 multi-scope example: the same verified phone is registered by the
    // South branch administrator through the real guarded ERP API.
    const south = accounts.branches[1],
      southSession = await login(south.branchAdminEmail);
    const extra = await json(
      api + base(south) + "/access/drivers",
      { name: "Demo Driver 2 (South cover)", phone: "+15555550102" },
      { authorization: `Bearer ${southSession.accessToken}` },
    );
    accounts.multiScopeDriver = {
      phone: "+15555550102",
      code: "123456",
      subject: extra.subject,
      tenantId,
      branchId: south.branchId,
    };
    save("accounts.json", accounts);
    console.log(
      "ERP guarded APIs: 2 years/classes, 40 students, 9 parents, 2 transport admins; 3 drivers (4 scoped phone registrations) and assignments committed with outbox.",
    );
  } finally {
    await app.delete();
    await pool.end();
  }
}
async function finish(c) {
  Object.assign(process.env, c.env);
  const { pool, fb } = services(c),
    { app, db } = firebase(fb);
  try {
    await until(
      async () =>
        Number(
          (
            await pool.query(
              "SELECT count(*) FROM stopiq_outbox WHERE status<>'delivered'",
            )
          ).rows[0].count,
        ) === 0,
      "all signed ERP outbox deliveries",
      600000,
    );
    const a = read("accounts.json");
    for (const branch of a.branches) {
      const rows = await db
        .collection(`tenants/${tenantId}/branches/${branch.branchId}/students`)
        .get();
      if (rows.size !== (branch.branchId === branches[0] ? 26 : 14))
        throw Error("Snapshot count mismatch");
    }
    // Login and exchange every recipient through the actual API/Functions paths; no fabricated transport claims.
    const { erpLogin, call } = require("./session.cjs");
    for (const p of a.parents) {
      const session = await erpLogin(p.email, "parent", p);
      await call(
        "registerNotificationDevice",
        {
          deviceId: "b4-dry-device",
          token: `b4-dry-token-${p.subject}`,
          platform: "android",
          appVersion: "B4",
          locale: "en",
        },
        session.idToken,
      );
    }
    for (const branch of a.branches)
      await erpLogin(branch.adminEmail, "transport_admin", branch);
    // Historical transport data is synthetic StopIQ-owned data, explicitly imported, not ERP master data.
    for (const route of a.routes) {
      const scope = {
          tenantId,
          branchId: route.branchId,
          schoolId: route.branchId,
        },
        basePath = `tenants/${tenantId}/branches/${route.branchId}`;
      const students = (
        await db
          .collection(`${basePath}/students`)
          .where("routeId", "==", route.routeId)
          .get()
      ).docs;
      for (let day = 1; day <= 30; day++) {
        const started = Date.now() - day * 86400000,
          tripId = `b4_history_${route.routeId}_${day}`,
          iso = (n) => new Date(n).toISOString();
        const guardianUids = [
          ...new Set(students.flatMap((d) => d.data().guardianUids)),
        ];
        const trip = {
          ...scope,
          tripId,
          busId: route.busId,
          routeId: route.routeId,
          driverId: route.driverId,
          guardianUids,
          type: "pickup",
          migratedHistory: true,
          status: "completed",
          startedAt: iso(started),
          completedAt: iso(started + 1800000),
          stops: route.stops,
          polyline: route.polyline,
          summary: {
            distanceMeters: 1800,
            durationSeconds: 1800,
            stationarySeconds: 60,
            sampleCount: 61,
            delayMinutes: 0,
          },
          stopStates: Object.fromEntries(
            route.stops.map((s) => [
              s.stopId,
              { status: "completed", at: iso(started + 900000) },
            ]),
          ),
        };
        const batch = db.batch();
        batch.set(db.doc(`${basePath}/trips/${tripId}`), trip);
        for (const s of students) {
          const row = {
            ...s.data(),
            tripId,
            studentId: s.id,
            studentName: s.data().displayName,
            status: "deboarded",
            boardedAt: iso(started + 300000),
            deboardedAt: iso(started + 1500000),
          };
          batch.set(
            db.doc(`${basePath}/trips/${tripId}/attendance/${s.id}`),
            row,
          );
          for (const [to, minutes] of [
            ["boarded", 5],
            ["deboarded", 25],
          ]) {
            batch.set(
              db.doc(`${basePath}/trips/${tripId}/events/${s.id}_${to}`),
              {
                ...row,
                to,
                commandId: `import_${tripId}_${to}`,
                at: iso(started + minutes * 60000),
              },
            );
          } /* Legacy import marker avoids claiming these are live boarding events. */
        }
        await batch.commit();
      }
    }
    save("seed-evidence.json", {
      project: "demo-stopiq",
      organization: 1,
      branches: 2,
      students: 40,
      guardians: 9,
      drivers: 3,
      routes: 3,
      vehicles: 3,
      historyTrips: 90,
      erpPath:
        "guarded HTTP mutations + access API + assignment API + signed transactional outbox → Functions → transport snapshots",
      verifiedAt: new Date().toISOString(),
    });
    console.log(
      "All outbox rows delivered; 40 real ERP snapshots, 90 historical trips, actual parent/admin login exchange verified.",
    );
  } finally {
    await app.delete();
    await pool.end();
  }
}
module.exports = { bootstrap, seed, finish, services, firebase, login };
if (require.main === module)
  (process.argv[2] === "bootstrap"
    ? bootstrap(config())
    : seed(config())
  ).catch((e) => {
    console.error(e);
    process.exit(1);
  });
