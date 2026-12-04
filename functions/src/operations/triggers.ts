import { callableOptions } from "../readiness/controls";
import { getFirestore, FieldPath } from "firebase-admin/firestore";
import { scheduledDelay } from "../notifications/domain";
import { getStorage } from "firebase-admin/storage";
import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { z, ZodError } from "zod";
import { transportRealtime } from "../realtime";
import { branchPath, id } from "../transport";
import { activeScope, pages, day, erpScope } from "./common";
import { AdminOperations } from "./admin";
import { LifecycleService } from "./lifecycle";
import { ReportService, validEmulatorSignature, signedObject } from "./reports";
import { createErpGateway, operationsGateway } from "./erp";
const db = () => getFirestore("transport"),
  rt = () => transportRealtime(),
  admin = () => new AdminOperations(db(), rt());
const safe = async <T>(fn: () => Promise<T>) => {
  try {
    return await fn();
  } catch (e) {
    if (e instanceof HttpsError) throw e;
    throw new HttpsError(
      e instanceof ZodError ? "invalid-argument" : "failed-precondition",
      e instanceof Error ? e.message : "Operation failed",
    );
  }
};
export const saveTransportVehicle = onCall(callableOptions, (req) =>
  safe(async () =>
    admin().vehicle(await activeScope(req.auth, "transport_admin"), req.data),
  ),
);
export const saveTransportDriver = onCall(callableOptions, (req) =>
  safe(async () =>
    admin().driver(await activeScope(req.auth, "transport_admin"), req.data),
  ),
);
export const deactivateTransportDriver = onCall(callableOptions, (req) =>
  safe(async () =>
    admin().deactivate(
      await activeScope(req.auth, "transport_admin"),
      id.parse(req.data?.uid),
    ),
  ),
);
export const saveTransportRoute = onCall(callableOptions, (req) =>
  safe(async () =>
    admin().route(await activeScope(req.auth, "transport_admin"), req.data),
  ),
);
export const assignTransportStudents = onCall(
  { ...callableOptions, timeoutSeconds: 540 },
  (req) =>
    safe(async () =>
      admin().assign(await activeScope(req.auth, "transport_admin"), req.data),
    ),
);
export const resolveTransportIncident = onCall(callableOptions, (req) =>
  safe(async () =>
    admin().incident(await activeScope(req.auth, "transport_admin"), req.data),
  ),
);
export const generateTransportReport = onCall(
  { ...callableOptions, timeoutSeconds: 540, memory: "1GiB" },
  (req) =>
    safe(async () =>
      new ReportService(db(), rt()).generate(
        await activeScope(req.auth, "transport_admin"),
        req.data,
      ),
    ),
);
export const transportPrivacyRequest = onCall(
  { ...callableOptions, timeoutSeconds: 540 },
  (req) =>
    safe(async () =>
      new LifecycleService(db(), rt()).privacy(
        await activeScope(req.auth, "transport_admin"),
        req.data,
      ),
    ),
);
export const runTransportRetention = onCall(
  { ...callableOptions, timeoutSeconds: 540 },
  (req) =>
    safe(async () => {
      const s = await activeScope(req.auth, "transport_admin");
      return new LifecycleService(db(), rt()).retain(
        branchPath(s),
        req.data?.dryRun !== false,
      );
    }),
);
export const listTransportErp = onCall(callableOptions, (req) =>
  safe(async () => {
    const s = await activeScope(req.auth, "transport_admin"),
      kind = z.enum(["staff", "classes"]).parse(req.data?.kind);
    return kind === "staff"
      ? operationsGateway(db()).staff(erpScope(s), req.data?.cursor)
      : {
          items: await createErpGateway(db()).getClassList(erpScope(s)),
          nextCursor: null,
        };
  }),
);
export const listTransportOperations = onCall(callableOptions, (req) =>
  safe(async () => {
    const s = await activeScope(req.auth, "transport_admin"),
      input = z
        .object({
          collection: z.enum([
            "buses",
            "drivers",
            "routes",
            "students",
            "trips",
            "notificationEvents",
            "reportDays",
            "incidents",
            "routeSubmissions",
            "overrides",
          ]),
          cursor: z.string().optional(),
          search: z.string().max(100).optional(),
          routeId: id.optional(),
          driverId: id.optional(),
          classId: id.optional(),
          unassigned: z.boolean().optional(),
          from: z.string().optional(),
          to: z.string().optional(),
          active: z.boolean().optional(),
        })
        .strict()
        .parse(req.data),
      base = branchPath(s);
    const timeZone = input.active
      ? ((await db().doc(`${base}/config/operations`).get()).data()?.timeZone ??
        "Asia/Kolkata")
      : "Asia/Kolkata";
    let query: FirebaseFirestore.Query = db().collection(
      `${base}/${input.collection}`,
    );
    if (input.routeId) query = query.where("routeId", "==", input.routeId);
    if (input.driverId) query = query.where("driverId", "==", input.driverId);
    if (input.classId) query = query.where("classId", "==", input.classId);
    if (input.unassigned) query = query.where("routeId", "==", "");
    if (input.active) query = query.where("status", "==", "in_progress");
    if (input.collection === "notificationEvents")
      query = query.where("type", "==", "sos_alert");
    const field =
      input.collection === "trips"
        ? "startedAt"
        : input.search
          ? input.collection === "students"
            ? "displayName"
            : input.collection === "drivers"
              ? "firstName"
              : input.collection === "buses"
                ? "plateNumber"
                : "name"
          : null;
    if (field && input.search)
      query = query
        .where(field, ">=", input.search)
        .where(field, "<=", input.search + "\uf8ff");
    if (input.collection === "trips") {
      if (input.from)
        query = query.where("startedAt", ">=", `${input.from}T00:00:00.000Z`);
      if (input.to)
        query = query.where("startedAt", "<=", `${input.to}T23:59:59.999Z`);
    }
    if (field) query = query.orderBy(field);
    query = query.orderBy(FieldPath.documentId());
    if (input.cursor) {
      const cursor = z
        .object({ id: id, value: z.string().nullable() })
        .parse(JSON.parse(input.cursor));
      query = field
        ? query.startAfter(cursor.value, cursor.id)
        : query.startAfter(cursor.id);
    }
    if (input.collection === "trips")
      query = query.select(
        "tripId",
        "routeId",
        "busId",
        "driverId",
        "status",
        "startedAt",
        "completedAt",
        "type",
        "summary",
        ...(input.active ? ["stops"] : []),
      );
    const rows = (await query.limit(50).get()).docs,
      items = await Promise.all(
        rows.map(async (d) => {
          const value = { ...d.data(), id: d.id };
          if (input.collection === "drivers") {
            const assigned = (
              await db()
                .collection(`${base}/buses`)
                .where("driverId", "==", d.id)
                .limit(2)
                .get()
            ).docs;
            return {
              ...value,
              busId: assigned[0]?.id ?? "",
              routeId: assigned[0]?.data().routeId ?? "",
            };
          }
          if (input.collection === "trips" && input.active) {
            const live = rt().ref(`liveTrips/${s.tenantId}/${d.id}`);
            const [position, eta] = await Promise.all([
              live.child("position").get(),
              live.child("eta").get(),
            ]);
            const p = { position: position.val(), eta: eta.val() };
            const incidents = await db()
              .collection(`${base}/incidents`)
              .where("tripId", "==", d.id)
              .where("status", "!=", "resolved")
              .limit(1)
              .get();
            return {
              ...value,
              position: p?.position ?? null,
              eta: p?.eta ?? null,
              hasSos: !incidents.empty,
              stale:
                !p.position ||
                Date.now() -
                  Number(p.position.capturedAt ?? p.position.ts ?? 0) >
                  60000,
              late: Object.entries(p.eta?.stops ?? {}).some(([stopId, e]) => {
                const stop = d
                  .data()
                  .stops?.find((x: { stopId: string }) => x.stopId === stopId);
                return (
                  stop &&
                  scheduledDelay(
                    d.data().startedAt,
                    stop.scheduledTime,
                    Number((e as { etaSeconds?: number }).etaSeconds ?? 0),
                    Date.now(),
                    timeZone,
                  ) > 5
                );
              }),
            };
          }
          if (input.collection === "notificationEvents") {
            return {
              ...value,
              incident: (
                await db().doc(`${base}/incidents/${d.id}`).get()
              ).data() ?? { status: "open" },
            };
          }
          return value;
        }),
      );
    const last = rows[rows.length - 1];
    return {
      items,
      nextCursor:
        rows.length === 50
          ? JSON.stringify({
              id: last.id,
              value: field ? last.data()[field] : null,
            })
          : null,
    };
  }),
);
export const transportTripDetail = onCall(callableOptions, (req) =>
  safe(async () => {
    const s = await activeScope(req.auth),
      input = z
        .object({ tripId: id, studentId: id.optional() })
        .strict()
        .parse(req.data),
      base = branchPath(s),
      ref = db().doc(`${base}/trips/${input.tripId}`),
      trip = (await ref.get()).data();
    if (!trip) throw new HttpsError("not-found", "Trip not found");
    if (s.role === "driver" && trip.driverId !== s.uid)
      throw new HttpsError("permission-denied", "Assigned driver required");
    if (s.role === "parent") {
      if (!input.studentId)
        throw new HttpsError("permission-denied", "Student required");
      const child = (
        await db().doc(`${base}/students/${input.studentId}`).get()
      ).data();
      if (!child?.guardianUids?.includes(s.uid))
        throw new HttpsError("permission-denied", "Linked guardian required");
    }
    let attendance: FirebaseFirestore.Query = ref.collection("attendance"),
      events: FirebaseFirestore.Query = ref.collection("events");
    if (s.role === "parent") {
      attendance = attendance.where("studentId", "==", input.studentId);
      events = events.where("studentId", "==", input.studentId);
    }
    const roster = (await attendance.limit(300).get()).docs.map((d) => ({
      id: d.id,
      ...d.data(),
    }));
    if (s.role === "parent" && !roster.length)
      throw new HttpsError("permission-denied", "Child was not on this trip");
    const timeline = (await events.orderBy("at").limit(600).get()).docs.map(
        (d) => d.data(),
      ),
      notifications =
        s.role === "transport_admin"
          ? (
              await db()
                .collection(`${base}/notificationEvents`)
                .where("tripId", "==", input.tripId)
                .limit(200)
                .get()
            ).docs.map((d) => d.data())
          : [];
    const points =
      s.role === "transport_admin" && !trip.rawGpsCompactedAt
        ? ((
            await rt()
              .ref(`liveTrips/${s.tenantId}/${input.tripId}/points`)
              .orderByChild("seq")
              .limitToLast(10000)
              .get()
          ).val() ?? {})
        : {};
    const photoRows = await Promise.all(
      roster.map(async (r) => {
        const child = (await db().doc(`${base}/students/${r.id}`).get()).data();
        return { ...r, photoUrl: child?.photoUrl ?? null };
      }),
    );
    return {
      trip:
        s.role === "parent"
          ? {
              tripId: input.tripId,
              status: trip.status,
              busId: trip.busId,
              summary: trip.summary ?? null,
              startedAt: trip.startedAt,
            }
          : trip,
      roster: photoRows,
      timeline,
      notifications,
      path:
        s.role === "transport_admin"
          ? (trip.compactedPolyline ??
            Object.values(points).sort(
              (a, b) =>
                Number((a as { seq: number }).seq) -
                Number((b as { seq: number }).seq),
            ))
          : [],
    };
  }),
);
export const parentTransportHistory = onCall(callableOptions, (req) =>
  safe(async () => {
    const s = await activeScope(req.auth, "parent"),
      input = z
        .object({ studentId: id, cursor: z.string().optional() })
        .parse(req.data),
      base = branchPath(s),
      student = (
        await db().doc(`${base}/students/${input.studentId}`).get()
      ).data();
    if (!student?.guardianUids?.includes(s.uid))
      throw new HttpsError("permission-denied", "Linked guardian required");
    let query = db()
      .collection(`${base}/trips`)
      .where("guardianUids", "array-contains", s.uid)
      .orderBy("startedAt", "desc")
      .orderBy(FieldPath.documentId());
    if (input.cursor) {
      const cursor = z
        .object({ at: z.string(), id: id })
        .parse(JSON.parse(input.cursor));
      query = query.startAfter(cursor.at, cursor.id);
    }
    const rows = (await query.limit(20).get()).docs;
    const items = await Promise.all(
      rows.map(async (d) => ({
        id: d.id,
        startedAt: d.data().startedAt,
        status: d.data().status,
        summary: d.data().summary ?? null,
        attendance:
          (
            await d.ref.collection("attendance").doc(input.studentId).get()
          ).data() ?? null,
      })),
    );
    return {
      items: items.filter((i) => i.attendance),
      nextCursor:
        rows.length === 20
          ? JSON.stringify({
              at: rows[rows.length - 1].data().startedAt,
              id: rows[rows.length - 1].id,
            })
          : null,
    };
  }),
);
export const transportContact = onCall(callableOptions, (req) =>
  safe(async () => {
    const s = await activeScope(req.auth),
      input = z.object({ studentId: id.optional() }).parse(req.data),
      base = branchPath(s),
      config = (await db().doc(`${base}/config/operations`).get()).data() ?? {};
    let busId = "";
    if (s.role === "parent") {
      const child = (
        await db()
          .doc(`${base}/students/${id.parse(input.studentId)}`)
          .get()
      ).data();
      if (!child?.guardianUids?.includes(s.uid))
        throw new HttpsError("permission-denied", "Linked guardian required");
      busId = child.busId ?? "";
    }
    const bus = busId
        ? (await db().doc(`${base}/buses/${busId}`).get()).data()
        : null,
      driver = bus?.driverId
        ? (await db().doc(`${base}/drivers/${bus.driverId}`).get()).data()
        : null;
    return {
      officePhone: config.officePhone ?? "",
      vehicleNumber: bus?.plateNumber ?? "",
      driverFirstName: driver?.firstName?.trim().split(/\s+/)[0] ?? "",
      driverPhone:
        config.driverContactMode === "direct"
          ? (driver?.phone ?? "")
          : config.driverContactMode === "call_through"
            ? (config.callThroughPhone ?? "")
            : "",
      masked: config.driverContactMode !== "direct",
    };
  }),
);
export const saveTransportOperationsConfig = onCall(callableOptions, (req) =>
  safe(async () => {
    const s = await activeScope(req.auth, "transport_admin"),
      config = z
        .object({
          gpsRetentionDays: z.number().int().min(1).max(3650),
          retentionDryRun: z.boolean(),
          officePhone: z.string().max(30),
          driverContactMode: z.enum(["masked", "direct", "call_through"]),
          callThroughPhone: z.string().max(30),
          timeZone: z.string().refine((v) => {
            try {
              new Intl.DateTimeFormat("en", { timeZone: v });
              return true;
            } catch {
              return false;
            }
          }),
        })
        .strict()
        .parse(req.data);
    await db()
      .doc(`${branchPath(s)}/config/operations`)
      .set({ ...config, tenantId: s.tenantId, branchId: s.branchId });
    return { saved: true };
  }),
);
export const materializeTransportTrip = onDocumentWritten(
  {
    database: "transport",
    document: "tenants/{tenantId}/branches/{branchId}/trips/{tripId}",
    retry: true,
  },
  async (e) => {
    if (e.data?.after.data()?.status === "completed")
      await new ReportService(db(), rt()).materialize(
        `tenants/${e.params.tenantId}/branches/${e.params.branchId}`,
        e.params.tripId,
      );
  },
);
export const materializeTransportNotification = onDocumentWritten(
  {
    database: "transport",
    document:
      "tenants/{tenantId}/branches/{branchId}/notificationEvents/{eventKey}",
    retry: true,
  },
  async (e) => {
    const data = e.data?.after.data();
    if (data?.type === "sos_alert") {
      const ref = db().doc(
        `tenants/${e.params.tenantId}/branches/${e.params.branchId}/incidents/${e.params.eventKey}`,
      );
      await db().runTransaction(async (tx) => {
        const existing = await tx.get(ref);
        if (!existing.exists)
          tx.create(ref, {
            tripId: data.tripId,
            eventKey: e.params.eventKey,
            createdAt: data.createdAt,
            status: "open",
          });
      });
    }
    if (data?.tripId)
      await new ReportService(db(), rt()).materialize(
        `tenants/${e.params.tenantId}/branches/${e.params.branchId}`,
        data.tripId,
      );
  },
);
export const transportNightly = onSchedule(
  {
    schedule: "every day 03:15",
    timeZone: "Asia/Kolkata",
    timeoutSeconds: 540,
    memory: "1GiB",
    retryCount: 3,
  },
  async () => {
    for await (const scopes of pages(
      db().collection("erpSyncScopes").where("enabled", "==", true),
    ))
      for (const row of scopes) {
        const s = row.data(),
          base = `tenants/${s.tenantId}/branches/${s.branchId}`,
          report = new ReportService(db(), rt()),
          lifecycle = new LifecycleService(db(), rt());
        for await (const trips of pages(
          db()
            .collection(`${base}/trips`)
            .where(
              "completedAt",
              ">=",
              new Date(Date.now() - 2 * 86400000).toISOString(),
            ),
        ))
          for (const trip of trips) await report.materialize(base, trip.id);
        const config =
          (await db().doc(`${base}/config/operations`).get()).data() ?? {};
        await report.daily(
          base,
          day(Date.now() - 86400000, config.timeZone ?? "Asia/Kolkata"),
        );
        await lifecycle.expiry(base);
        await lifecycle.retain(base, config.retentionDryRun !== false);
      }
  },
);
export const downloadEmulatorReport = onRequest(async (req, res) => {
  const path = String(req.query.path ?? ""),
    expires = Number(req.query.expires),
    signature = String(req.query.signature ?? "");
  if (
    !process.env.FIREBASE_STORAGE_EMULATOR_HOST ||
    process.env.GCLOUD_PROJECT !== "demo-stopiq" ||
    !/^tenants\/[\w-]+\/branches\/[\w-]+\/(reports\/[\w.-]+|vehicleDocuments\/[\w-]+\/[\w.-]+)$/.test(
      path,
    ) ||
    !validEmulatorSignature(path, expires, signature)
  ) {
    res.status(403).send("Expired or invalid report capability");
    return;
  }
  const file = getStorage().bucket("demo-stopiq.appspot.com").file(path);
  const [metadata] = await file.getMetadata();
  res.set("Content-Type", metadata.contentType ?? "application/octet-stream");
  res.set("Cache-Control", "private, no-store");
  res.send((await file.download())[0]);
});

export const transportVehicleDocument = onCall(callableOptions, (req) =>
  safe(async () => {
    const s = await activeScope(req.auth, "transport_admin"),
      input = z
        .object({ busId: id, kind: z.enum(["insurance", "fitness", "permit"]) })
        .strict()
        .parse(req.data);
    const base = branchPath(s),
      bus = (await db().doc(`${base}/buses/${input.busId}`).get()).data(),
      path = bus?.documents?.[input.kind];
    if (
      typeof path !== "string" ||
      !path.startsWith(`${base}/vehicleDocuments/${input.busId}/`) ||
      path.includes("..")
    )
      throw new HttpsError("not-found", "Document not found");
    return signedObject(path);
  }),
);

export const driverTransportRoster = onCall(callableOptions, (req) =>
  safe(async () => {
    const s = await activeScope(req.auth, "driver"),
      input = z
        .object({ type: z.enum(["pickup", "drop"]) })
        .strict()
        .parse(req.data),
      base = branchPath(s);
    const buses = (
      await db()
        .collection(`${base}/buses`)
        .where("driverId", "==", s.uid)
        .limit(2)
        .get()
    ).docs;
    const config = (await db().doc(`${base}/config/operations`).get()).data(),
      today = day(Date.now(), config?.timeZone ?? "Asia/Kolkata");
    if (buses.length !== 1) return { date: today, students: [] };
    const rows = (
      await db()
        .collection(`${base}/students`)
        .where("busId", "==", buses[0].id)
        .limit(100)
        .get()
    ).docs;
    const overrides = (
      await db()
        .collection(`${base}/overrides`)
        .where("date", "==", today)
        .where("status", "==", "approved")
        .limit(100)
        .get()
    ).docs.map((d) => d.data());
    return {
      date: today,
      students: rows.map((d) => {
        const x = d.data();
        return {
          studentId: d.id,
          displayName: x.displayName,
          class: x.class,
          photoUrl: x.photoUrl ?? null,
          stopId:
            overrides.find((o) => o.studentId === d.id)?.overrideStopId ??
            (input.type === "pickup" ? x.pickupStopId : x.dropStopId),
        };
      }),
    };
  }),
);
