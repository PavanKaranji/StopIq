import {
  transportClaims,
  withTransportClaims,
  withoutTransportClaims,
} from "../claims";
import { Firestore, DocumentData } from "firebase-admin/firestore";
import { Database } from "firebase-admin/database";
import { getAuth } from "firebase-admin/auth";
import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import {
  Scope,
  branchPath,
  id,
  stopSchema,
  TransportService,
} from "../transport";
import { ErpSyncService } from "../erp/sync";
import {
  operationsGateway,
  createErpGateway,
  TransportLink,
  ErpOperationsGateway,
} from "./erp";
import {
  assertAdmin,
  pages,
  writeAudit,
  userIfExists,
  erpScope,
} from "./common";
import { digest } from "../notifications/domain";
const date = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/)
  .refine((v) => new Date(v).toISOString().startsWith(v));
const optionalDate = date.nullable().default(null);
export const vehicleSchema = z
  .object({
    busId: id,
    plateNumber: z.string().trim().min(2).max(30),
    capacity: z.number().int().min(1).max(100),
    make: z.string().max(80),
    model: z.string().max(80),
    insuranceExpiry: optionalDate,
    fitnessExpiry: optionalDate,
    permitExpiry: optionalDate,
    documents: z.record(z.string(), z.string()).default({}),
  })
  .strict();
export const routeSchema = z
  .object({
    routeId: id,
    name: z.string().min(1).max(150),
    busId: id,
    driverId: id,
    stops: z.array(stopSchema).min(1).max(100),
    polyline: z
      .array(
        z.object({
          lat: z.number().min(-90).max(90),
          lng: z.number().min(-180).max(180),
        }),
      )
      .max(10000),
    amDeparture: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/),
    pmDeparture: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/),
    pmStops: z.array(stopSchema).min(1).max(100),
    cloneFrom: id.optional(),
  })
  .strict();
export function assignmentConflicts(
  students: DocumentData[],
  route: DocumentData,
  bus: DocumentData,
  input: {
    studentIds: string[];
    pickupStopId: string;
    dropStopId: string;
    move: boolean;
  },
) {
  const errors: string[] = [];
  const chosen = new Set(input.studentIds);
  const ids = new Set((route.stops ?? []).map((s: DocumentData) => s.stopId));
  if (!ids.has(input.pickupStopId) || !ids.has(input.dropStopId))
    errors.push("no_stop");
  if (input.studentIds.some((id) => !students.some((s) => s.studentId === id)))
    errors.push("missing_student");
  if (
    !input.move &&
    students.some(
      (s) =>
        chosen.has(s.studentId) && s.routeId && s.routeId !== route.routeId,
    )
  )
    errors.push("two_routes");
  if (
    students.filter(
      (s) => s.routeId === route.routeId || chosen.has(s.studentId),
    ).length > bus.capacity
  )
    errors.push("over_capacity");
  return errors;
}
export class AdminOperations {
  constructor(
    readonly db: Firestore,
    readonly rt: Database,
    readonly erp: ErpOperationsGateway = operationsGateway(db),
  ) {}
  async vehicle(s: Scope, data: unknown) {
    assertAdmin(s);
    const v = vehicleSchema.parse(data),
      base = branchPath(s),
      ref = this.db.doc(`${base}/buses/${v.busId}`);
    for (const value of Object.values(v.documents))
      if (
        !value.startsWith(`${base}/vehicleDocuments/${v.busId}/`) ||
        value.includes("..")
      )
        throw new HttpsError("invalid-argument", "Invalid document path");
    await this.db.runTransaction(async (tx) => {
      const old = (await tx.get(ref)).data();
      if (old?.activeTripId)
        throw new HttpsError(
          "failed-precondition",
          "Vehicle has an active trip",
        );
      const assignmentLock = await tx.get(
        this.db.doc(`${base}/operationLocks/assignment`),
      );
      if (assignmentLock.exists)
        throw new HttpsError("aborted", "Assignment in progress");
      const students = await tx.get(
        this.db.collection(`${base}/students`).where("busId", "==", v.busId),
      );
      if (students.size > v.capacity)
        throw new HttpsError("failed-precondition", "over_capacity");
      tx.set(
        ref,
        {
          ...v,
          tenantId: s.tenantId,
          branchId: s.branchId,
          schoolId: s.branchId,
          ...(!old ? { status: "offline", routeId: "", driverId: "" } : {}),
        },
        { merge: true },
      );
    });
    await writeAudit(this.db, s, "vehicle_saved", v.busId);
    return { saved: true };
  }
  async route(s: Scope, data: unknown) {
    assertAdmin(s);
    const r = routeSchema.parse(data),
      base = branchPath(s);
    if (
      new Set(r.stops.map((x) => x.stopId)).size !== r.stops.length ||
      r.pmStops.some((x) => !r.stops.some((y) => y.stopId === x.stopId)) ||
      r.pmStops.length !== r.stops.length ||
      new Set(r.pmStops.map((x) => x.stopId)).size !== r.pmStops.length
    )
      throw new HttpsError("invalid-argument", "AM/PM stop sets must match");
    await this.db.runTransaction(async (tx) => {
      const ref = this.db.doc(`${base}/routes/${r.routeId}`),
        old = (await tx.get(ref)).data(),
        busRef = this.db.doc(`${base}/buses/${r.busId}`),
        bus = (await tx.get(busRef)).data();
      const assignmentLock = await tx.get(
        this.db.doc(`${base}/operationLocks/assignment`),
      );
      if (
        assignmentLock.exists &&
        (assignmentLock.data()?.commandId !== `route_${r.routeId}` ||
          assignmentLock.data()?.fingerprint !== digest(r))
      )
        throw new HttpsError("aborted", "Assignment in progress");
      const driver = (
        await tx.get(this.db.doc(`${base}/drivers/${r.driverId}`))
      ).data();
      const original =
        old?.busId && old.busId !== r.busId
          ? await tx.get(this.db.doc(`${base}/buses/${old.busId}`))
          : null;
      const conflicts = await tx.get(
        this.db.collection(`${base}/buses`).where("driverId", "==", r.driverId),
      );
      const students = await tx.get(
        this.db
          .collection(`${base}/students`)
          .where("routeId", "==", r.routeId),
      );
      if (
        !bus ||
        bus.activeTripId ||
        original?.data()?.activeTripId ||
        !driver ||
        driver.active !== true
      )
        throw new HttpsError(
          "failed-precondition",
          "Vehicle or driver unavailable",
        );
      if (conflicts.docs.some((d) => d.id !== r.busId && d.data().routeId))
        throw new HttpsError("failed-precondition", "Driver already assigned");
      if (bus.routeId && bus.routeId !== r.routeId)
        throw new HttpsError(
          "failed-precondition",
          "Vehicle already has another route",
        );
      if (students.size > bus.capacity)
        throw new HttpsError("failed-precondition", "over_capacity");
      if (
        students.docs.some(
          (d) =>
            ![d.data().pickupStopId, d.data().dropStopId].every((stop) =>
              r.stops.some((x) => x.stopId === stop),
            ),
        )
      )
        throw new HttpsError(
          "failed-precondition",
          "An assigned student stop would be removed",
        );
      const { cloneFrom, ...route } = r;
      void cloneFrom;
      tx.set(
        ref,
        {
          ...route,
          tenantId: s.tenantId,
          branchId: s.branchId,
          schoolId: s.branchId,
          routeSetupStatus: "active",
          stops: r.stops.map((x, i) => ({ ...x, sequence: i + 1 })),
          pmStops: r.pmStops.map((x, i) => ({ ...x, sequence: i + 1 })),
        },
        { merge: true },
      );
      tx.set(this.db.doc(`${base}/operationLocks/assignment`), {
        commandId: `route_${r.routeId}`,
        fingerprint: digest(r),
      });
      tx.update(busRef, { routeId: r.routeId, driverId: r.driverId });
      if (original) tx.update(original.ref, { routeId: "", driverId: "" });
    });
    await new ErpSyncService(
      this.db,
      this.rt,
      createErpGateway(this.db),
    ).reconcile(erpScope(s), `route_saved:${r.routeId}`);
    await this.db.doc(`${base}/operationLocks/assignment`).delete();
    await writeAudit(this.db, s, "route_saved", r.routeId);
    return { saved: true };
  }
  async driver(s: Scope, data: unknown) {
    assertAdmin(s);
    const input = z
      .object({
        uid: id.optional(),
        staffId: id.optional(),
        phone: z
          .string()
          .regex(/^\+[1-9]\d{7,14}$/)
          .optional(),
        firstName: z.string().min(1).max(80),
        licenceNumber: z.string().min(1).max(80),
        licenceExpiry: date,
        active: z.boolean(),
      })
      .strict()
      .parse(data);
    let user = input.uid ? await userIfExists(input.uid) : null;
    if (input.staffId) {
      let cursor: string | undefined;
      let staff;
      do {
        const p = await this.erp.staff(erpScope(s), cursor);
        staff = p.items.find((x) => x.staffId === input.staffId);
        cursor = p.nextCursor ?? undefined;
      } while (!staff && cursor);
      if (!staff) throw new HttpsError("not-found", "ERP staff not found");
      user = await userIfExists(staff.uid);
      if (!user)
        throw new HttpsError(
          "failed-precondition",
          "ERP staff Auth account is not provisioned",
        );
    }
    if (!user && input.phone) {
      try {
        user = await getAuth().getUserByPhoneNumber(input.phone);
      } catch (e) {
        if ((e as { code: string }).code !== "auth/user-not-found") throw e;
        user = await getAuth().createUser({
          phoneNumber: input.phone,
          displayName: input.firstName,
        });
      }
    }
    if (!user)
      throw new HttpsError(
        "invalid-argument",
        "Existing staff/UID or phone required",
      );
    const claims = transportClaims(user.customClaims);
    if (!claims.role && user.customClaims?.role && !input.staffId) {
      throw new HttpsError(
        "failed-precondition",
        "An existing ERP identity requires a verified branch staff link.",
      );
    }
    if (
      claims.tenantId &&
      (claims.tenantId !== s.tenantId || claims.branchId !== s.branchId)
    )
      throw new HttpsError(
        "permission-denied",
        "Account belongs to another scope",
      );
    if (claims.role && claims.role !== "driver")
      throw new HttpsError(
        "failed-precondition",
        "Account has another transport role",
      );
    const ref = this.db.doc(`${branchPath(s)}/drivers/${user.uid}`);
    await ref.set(
      {
        tenantId: s.tenantId,
        branchId: s.branchId,
        uid: user.uid,
        firstName: input.firstName,
        phone: user.phoneNumber ?? input.phone ?? "",
        staffId: input.staffId ?? "",
        licenceNumber: input.licenceNumber,
        licenceExpiry: input.licenceExpiry,
        active: input.active,
        updatedAt: Date.now(),
      },
      { merge: true },
    );
    if (!input.active) await this.deactivate(s, user.uid);
    else {
      await getAuth().setCustomUserClaims(
        user.uid,
        withTransportClaims(user.customClaims ?? {}, {
          tenantId: s.tenantId,
          branchId: s.branchId,
          role: "driver",
        }),
      );
      await this.db
        .doc(`driverAccess/${user.uid}`)
        .set({ active: true, tenantId: s.tenantId, branchId: s.branchId });
      await this.rt.ref(`driverAccess/${user.uid}`).set({ active: true });
      await this.db.doc(`${branchPath(s)}/users/${user.uid}`).set(
        {
          uid: user.uid,
          tenantId: s.tenantId,
          branchId: s.branchId,
          schoolId: s.branchId,
          role: "driver",
          name: input.firstName,
          createdAt: new Date().toISOString(),
          updatedAt: new Date().toISOString(),
        },
        { merge: true },
      );
    }
    await writeAudit(this.db, s, "driver_saved", user.uid, {
      active: input.active,
    });
    return { uid: user.uid, active: input.active };
  }
  async deactivate(s: Scope, uid: string) {
    assertAdmin(s);
    const user = await userIfExists(id.parse(uid));
    const record = (
      await this.db.doc(`${branchPath(s)}/drivers/${uid}`).get()
    ).data();
    const scopedClaims = transportClaims(user?.customClaims);
    const claimsMatch =
      scopedClaims.tenantId === s.tenantId &&
      scopedClaims.branchId === s.branchId &&
      scopedClaims.role === "driver";
    const retryMatch =
      record?.tenantId === s.tenantId &&
      record.branchId === s.branchId &&
      !scopedClaims.role &&
      !scopedClaims.tenantId;
    if (!user || (!claimsMatch && !retryMatch))
      throw new HttpsError("permission-denied", "Scoped driver required");
    // Deny old ID tokens first. Claims/revocation alone do not invalidate a cached JWT immediately.
    await this.db
      .doc(`driverAccess/${uid}`)
      .set({ active: false, tenantId: s.tenantId, branchId: s.branchId });
    await this.rt.ref(`driverAccess/${uid}`).set({ active: false });
    const claims = withoutTransportClaims(user.customClaims);
    await getAuth().setCustomUserClaims(uid, claims);
    await getAuth().revokeRefreshTokens(uid);
    const base = branchPath(s);
    await this.db.recursiveDelete(
      this.db.collection(`${base}/users/${uid}/devices`),
    );
    await this.db
      .doc(`${base}/drivers/${uid}`)
      .set({ active: false }, { merge: true });
    // Finish assigned active trips through the existing idempotent history finalizer.
    for await (const rows of pages(
      this.db
        .collection(`${base}/trips`)
        .where("driverId", "==", uid)
        .where("status", "in", ["starting", "in_progress", "closing"]),
    )) {
      for (const row of rows)
        await new TransportService(this.db, this.rt).end(
          { ...s, uid, role: "driver" },
          row.id,
          true,
        );
    }
    await writeAudit(this.db, s, "driver_deactivated", uid);
    return { revoked: true };
  }
  async assign(s: Scope, data: unknown) {
    assertAdmin(s);
    const input = z
        .object({
          commandId: id,
          studentIds: z.array(id).min(1).max(100),
          routeId: id,
          pickupStopId: id,
          dropStopId: id,
          move: z.boolean().default(false),
          preview: z.boolean().default(true),
        })
        .strict()
        .parse(data),
      base = branchPath(s),
      command = this.db.doc(`${base}/assignmentCommands/${input.commandId}`),
      fingerprint = digest({ ...input, preview: false });
    const old = (await command.get()).data();
    if (old) {
      if (old.fingerprint !== fingerprint)
        throw new HttpsError("already-exists", "Command reused");
      if (old.status === "complete") return { applied: true };
    }
    const route = (
      await this.db.doc(`${base}/routes/${input.routeId}`).get()
    ).data();
    if (!route) throw new HttpsError("not-found", "Route not found");
    const bus = (
      await this.db.doc(`${base}/buses/${route.busId}`).get()
    ).data();
    if (!bus) throw new HttpsError("not-found", "Vehicle not found");
    const students: DocumentData[] = [];
    for await (const rows of pages(this.db.collection(`${base}/students`)))
      students.push(...rows.map((d) => ({ ...d.data(), studentId: d.id })));
    const errors = assignmentConflicts(students, route, bus, input);
    if (input.preview)
      return { conflicts: errors, count: input.studentIds.length };
    if (errors.length)
      throw new HttpsError("failed-precondition", errors.join(","));
    if (
      students.some(
        (x) => input.studentIds.includes(x.studentId) && x.privacySuppressed,
      )
    )
      throw new HttpsError(
        "failed-precondition",
        "Student is suppressed for privacy",
      );
    // Branch-level command lock serializes capacity checks across separate admins and retries.
    const lock = this.db.doc(`${base}/operationLocks/assignment`);
    await this.db.runTransaction(async (tx) => {
      const held = (await tx.get(lock)).data();
      if (held?.commandId && held.commandId !== input.commandId)
        throw new HttpsError(
          "aborted",
          "Another assignment requires completion",
        );
      tx.set(lock, { commandId: input.commandId });
      tx.set(command, { fingerprint, status: "pending", at: Date.now() });
    });
    const freshRoute = (
      await this.db.doc(`${base}/routes/${input.routeId}`).get()
    ).data();
    const freshBus = freshRoute
      ? (await this.db.doc(`${base}/buses/${freshRoute.busId}`).get()).data()
      : null;
    const freshStudents: DocumentData[] = [];
    for await (const rows of pages(this.db.collection(`${base}/students`)))
      freshStudents.push(
        ...rows.map((d) => ({ ...d.data(), studentId: d.id })),
      );
    const freshErrors =
      freshRoute && freshBus
        ? assignmentConflicts(freshStudents, freshRoute, freshBus, input)
        : ["missing_route"];
    if (
      freshErrors.length ||
      freshStudents.some(
        (x) => input.studentIds.includes(x.studentId) && x.privacySuppressed,
      )
    ) {
      await lock.delete();
      throw new HttpsError(
        "failed-precondition",
        freshErrors.join(",") || "Student is suppressed for privacy",
      );
    }
    const active = await this.db
      .collection(`${base}/trips`)
      .where("status", "in", ["starting", "in_progress", "closing"])
      .limit(1)
      .get();
    if (!active.empty) {
      await lock.delete();
      throw new HttpsError(
        "failed-precondition",
        "Complete active branch trips before changing assignments",
      );
    }
    const branch = await createErpGateway(this.db).getBranch(erpScope(s)),
      links: TransportLink[] = input.studentIds.map((studentId) => ({
        studentId,
        routeId: input.routeId,
        pickupStopId: input.pickupStopId,
        dropStopId: input.dropStopId,
        academicYearId: branch.academicYearId,
        status: "active",
      }));
    try {
      await this.erp.assign(erpScope(s), links, input.commandId);
      await new ErpSyncService(
        this.db,
        this.rt,
        createErpGateway(this.db),
      ).reconcile(erpScope(s), `assignment:${input.commandId}`);
      await command.update({ status: "complete" });
      await lock.delete();
    } catch (e) {
      await command.update({
        status: "retry",
        error: e instanceof Error ? e.message : "ERP failure",
      });
      throw e;
    }
    await writeAudit(this.db, s, "students_assigned", input.routeId, {
      studentIds: input.studentIds,
    });
    return { applied: true };
  }
  async incident(s: Scope, data: unknown) {
    assertAdmin(s);
    const input = z
        .object({
          eventKey: id,
          status: z.enum(["acknowledged", "resolved"]),
          note: z.string().trim().min(1).max(1000),
          commandId: id,
        })
        .strict()
        .parse(data),
      base = branchPath(s),
      ref = this.db.doc(`${base}/incidents/${input.eventKey}`),
      source = await this.db
        .doc(`${base}/notificationEvents/${input.eventKey}`)
        .get();
    if (source.data()?.type !== "sos_alert")
      throw new HttpsError("not-found", "SOS not found");
    await this.db.runTransaction(async (tx) => {
      const old = (await tx.get(ref)).data(),
        audit = ref.collection("timeline").doc(input.commandId);
      if ((await tx.get(audit)).exists) return;
      if (old?.status === "resolved" && input.status !== "resolved")
        throw new HttpsError(
          "failed-precondition",
          "Incident already resolved",
        );
      tx.set(
        ref,
        {
          eventKey: input.eventKey,
          status: input.status,
          tripId: source.data()!.tripId,
          updatedAt: Date.now(),
          updatedBy: s.uid,
        },
        { merge: true },
      );
      tx.create(audit, {
        actorUid: s.uid,
        status: input.status,
        note: input.note,
        at: Date.now(),
      });
    });
    return { saved: true };
  }
}
