import { transportClaims } from "./claims";
import { createHash } from "node:crypto";
import { accumulate, Point } from "./telemetry";
import { simplifyPolyline } from "./geometry";
import { Firestore, FieldValue } from "firebase-admin/firestore";
import { Database } from "firebase-admin/database";
import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";

export const id = z.string().regex(/^[A-Za-z0-9_-]{1,128}$/);
export const scopeSchema = z.object({
  tenantId: id,
  branchId: id,
  role: z.enum(["transport_admin", "driver", "parent"]),
});
export type Scope = z.infer<typeof scopeSchema> & { uid: string };
export function scopeFor(
  auth: { uid: string; token: Record<string, unknown> } | undefined,
  role?: Scope["role"],
): Scope {
  if (!auth) throw new HttpsError("unauthenticated", "Sign in first.");
  const parsed = scopeSchema.safeParse(transportClaims(auth.token));
  if (!parsed.success || (role && parsed.data.role !== role))
    throw new HttpsError(
      "permission-denied",
      "Transport scope or role is not authorized.",
    );
  return { ...parsed.data, uid: auth.uid };
}
export function branchPath(s: Scope) {
  return `tenants/${s.tenantId}/branches/${s.branchId}`;
}
const stamp = (s: Scope) => ({ tenantId: s.tenantId, branchId: s.branchId });
function requireThat(ok: unknown, message: string): asserts ok {
  if (!ok) throw new HttpsError("failed-precondition", message);
}
export const startSchema = z
  .object({ busId: id, type: z.enum(["pickup", "drop"]), commandId: id })
  .strict();
export const endSchema = z.object({ tripId: id }).strict();
const statusSchema = z.enum(["not_boarded", "boarded", "absent", "deboarded"]);
export const attendanceSchema = z
  .object({
    tripId: id,
    stopId: id,
    studentIds: z.array(id).min(1).max(100),
    status: statusSchema,
    expectedStatus: statusSchema.optional(),
    bulk: z.boolean(),
    commandId: id,
  })
  .strict();
export const stopSchema = z.object({
  stopId: id,
  name: z.string().min(1).max(200),
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  sequence: z.number().int().positive(),
  scheduledTime: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/),
  radiusMeters: z.number().min(10).max(1000).optional(),
});
export function normalizeStops(raw: unknown, submissionId: string) {
  return z
    .array(z.record(z.string(), z.unknown()))
    .min(1)
    .max(100)
    .parse(raw)
    .map((s, i) =>
      stopSchema.parse({
        ...s,
        stopId: s.stopId ?? `${submissionId}_stop_${i + 1}`,
        scheduledTime: s.scheduledTime ?? "08:00",
        sequence: i + 1,
      }),
    );
}
export function nextAttendance(
  current: string,
  desired: string,
  type: string,
  bulk: boolean,
  expected?: string,
): boolean {
  if (current === desired) return false;
  if (bulk)
    return (
      (desired === "boarded" && current === "not_boarded") ||
      (desired === "deboarded" && type === "drop" && current === "boarded")
    );
  requireThat(
    expected === current,
    "Attendance changed; refresh before retrying.",
  );
  const transitions: Record<string, string[]> = {
    not_boarded: ["boarded", "absent"],
    boarded:
      type === "drop"
        ? ["deboarded", "absent", "not_boarded"]
        : ["absent", "not_boarded"],
    absent: ["not_boarded"],
    deboarded: ["not_boarded"],
  };
  requireThat(
    transitions[current]?.includes(desired),
    "Invalid attendance transition.",
  );
  return true;
}

export class TransportService {
  constructor(
    readonly db: Firestore,
    readonly realtime: Database,
  ) {}
  async driverEnabled(s: Scope) {
    if (
      (await this.db.doc(`driverAccess/${s.uid}`).get()).data()?.active ===
      false
    )
      throw new HttpsError("permission-denied", "Driver access revoked.");
  }
  branch(s: Scope) {
    return this.db.doc(branchPath(s));
  }
  async start(s: Scope, input: z.infer<typeof startSchema>) {
    requireThat(s.role === "driver", "Driver required.");
    await this.driverEnabled(s);
    const base = this.branch(s),
      busRef = base.collection("buses").doc(input.busId);
    const result = await this.db.runTransaction(async (tx) => {
      const leaseId = createHash("sha256")
        .update(JSON.stringify([s.tenantId, s.branchId]))
        .digest("hex");
      if (
        (
          await tx.get(
            this.db.doc(`${branchPath(s)}/operationLocks/assignment`),
          )
        ).exists
      )
        throw new HttpsError(
          "failed-precondition",
          "Student assignment is being applied.",
        );
      const syncLease = (
        await tx.get(this.db.doc(`erpSyncLeases/${leaseId}`))
      ).data();
      requireThat(
        !syncLease || syncLease.expiresAt <= Date.now(),
        "ERP snapshot refresh in progress; retry shortly.",
      );
      const bus = (await tx.get(busRef)).data();
      requireThat(
        bus?.driverId === s.uid,
        "Bus is not assigned to this driver.",
      );
      if (bus.activeTripId) {
        const active = (
          await tx.get(base.collection("trips").doc(bus.activeTripId))
        ).data();
        requireThat(
          active?.driverId === s.uid &&
            active.type === input.type &&
            ["starting", "in_progress"].includes(active.status),
          "An incompatible trip is already active.",
        );
        return active;
      }
      requireThat(
        (
          await tx.get(this.db.doc(`tenants/${s.tenantId}/config/release`))
        ).data()?.acceptNewTrips !== false,
        "New trips are paused by the transport office.",
      );
      const tripRef = base.collection("trips").doc(input.commandId);
      requireThat(
        !(await tx.get(tripRef)).exists,
        "This start command was already completed. Use a new command.",
      );
      requireThat(bus.routeId, "Bus has no route.");
      const route = (
        await tx.get(base.collection("routes").doc(bus.routeId))
      ).data();
      requireThat(
        route?.driverId === s.uid &&
          route.busId === input.busId &&
          route.routeSetupStatus === "active",
        "Route must be active and assigned.",
      );
      const stops = z
        .array(stopSchema)
        .min(1)
        .parse(
          input.type === "drop" ? (route.pmStops ?? route.stops) : route.stops,
        );
      const students = await tx.get(
        base.collection("students").where("busId", "==", input.busId),
      );
      requireThat(
        students.size > 0 && students.size <= 300,
        "Trip requires 1–300 ERP student snapshots.",
      );
      const date = new Intl.DateTimeFormat("en-CA", {
        timeZone: "Asia/Kolkata",
        year: "numeric",
        month: "2-digit",
        day: "2-digit",
      }).format(new Date());
      const overrides = await tx.get(
        base.collection("overrides").where("date", "==", date),
      );
      const guardianUids = [
        ...new Set(
          students.docs.flatMap((d) => d.data().guardianUids as string[]),
        ),
      ];
      const trip = {
        ...stamp(s),
        tripId: tripRef.id,
        busId: input.busId,
        routeId: bus.routeId,
        routeName: route.name ?? bus.routeId,
        driverId: s.uid,
        guardianUids,
        type: input.type,
        status: "starting",
        startedAt: new Date().toISOString(),
        completedAt: null,
        stops,
        scheduledDeparture:
          input.type === "drop"
            ? (route.pmDeparture ?? null)
            : (route.amDeparture ?? null),
        polyline:
          input.type === "drop" && route.pmStops
            ? [...(route.polyline ?? [])].reverse()
            : (route.polyline ?? []),
        stopStates: {},
      };
      tx.create(tripRef, trip);
      for (const student of students.docs) {
        const d = student.data();
        const override = overrides.docs
          .map((o) => o.data())
          .find((o) => o.studentId === student.id && o.status === "approved");
        const stopId =
          override?.overrideStopId ??
          (input.type === "drop"
            ? (d.dropStopId ?? d.defaultStopId)
            : (d.pickupStopId ?? d.defaultStopId));
        requireThat(
          stops.some((stop) => stop.stopId === stopId),
          "Student stop is not on the route.",
        );
        requireThat(
          Array.isArray(d.guardianUids) &&
            d.guardianUids.every((u: unknown) => typeof u === "string"),
          "Invalid ERP guardian snapshot.",
        );
        tx.create(tripRef.collection("attendance").doc(student.id), {
          ...stamp(s),
          studentId: student.id,
          studentName: d.name,
          photoUrl: d.photoUrl ?? null,
          stopId,
          driverId: s.uid,
          guardianUids: d.guardianUids,
          status: "not_boarded",
          boardedAt: null,
          deboardedAt: null,
          markedBy: null,
          markedVia: null,
        });
      }
      tx.update(busRef, { activeTripId: tripRef.id, status: "starting" });
      return trip;
    });
    if (result.status === "starting") {
      const access = this.realtime.ref(
        `liveTrips/${s.tenantId}/${result.tripId}/access`,
      );
      // Closed is a tombstone: a delayed/retried start can never reopen it.
      const grant = await access.transaction((old) =>
        old?.status === "closed"
          ? undefined
          : {
              ...stamp(s),
              driverId: s.uid,
              status: "active",
              guardians: Object.fromEntries(
                result.guardianUids.map((u: string) => [u, true]),
              ),
              startedAt: Date.parse(result.startedAt),
              expiresAt: Date.now() + 8 * 60 * 60 * 1000,
            },
      );
      requireThat(grant.committed, "Trip has already closed.");
      await this.db.runTransaction(async (tx) => {
        const tripRef = base.collection("trips").doc(result.tripId);
        const current = (await tx.get(tripRef)).data();
        requireThat(
          current && ["starting", "in_progress"].includes(current.status),
          "Trip is closing.",
        );
        tx.update(tripRef, { status: "in_progress" });
        tx.update(busRef, { status: "en_route" });
      });
    }
    return { tripId: result.tripId, type: result.type };
  }
  async end(s: Scope, tripId: string, administratorFinalization = false) {
    requireThat(s.role === "driver", "Driver required.");
    if (!administratorFinalization) await this.driverEnabled(s);
    const base = this.branch(s),
      ref = base.collection("trips").doc(tripId);
    const trip = await this.db.runTransaction(async (tx) => {
      const d = (await tx.get(ref)).data();
      requireThat(
        d?.driverId === s.uid,
        "Trip is not assigned to this driver.",
      );
      if (d.status === "completed") return d;
      const bus = (await tx.get(base.collection("buses").doc(d.busId))).data();
      requireThat(
        bus?.driverId === s.uid && bus.activeTripId === tripId,
        "Bus assignment changed.",
      );
      requireThat(
        ["starting", "in_progress", "closing"].includes(d.status),
        "Trip cannot be ended.",
      );
      tx.update(ref, {
        status: "closing",
        closingAt: d.closingAt ?? new Date().toISOString(),
      });
      return d;
    });
    await this.realtime.ref(`liveTrips/${s.tenantId}/${tripId}/access`).set({
      ...stamp(s),
      driverId: s.uid,
      status: "closed",
      expiresAt: 0,
      guardians: {},
    });
    const points =
      (
        await this.realtime
          .ref(`liveTrips/${s.tenantId}/${tripId}/points`)
          .get()
      ).val() ?? {};
    const metrics = accumulate(Object.values(points) as Point[]);
    await this.db.runTransaction(async (tx) => {
      const current = (await tx.get(ref)).data();
      const busRef = base.collection("buses").doc(trip.busId),
        bus = (await tx.get(busRef)).data();
      if (current?.status === "completed") return;
      requireThat(current?.status === "closing", "Trip state changed.");
      tx.update(ref, {
        status: "completed",
        completedAt: new Date().toISOString(),
        summary: {
          distanceMeters: Math.round(metrics.distanceMeters),
          durationSeconds: Math.max(
            0,
            Math.round(
              (Date.parse(current.closingAt) - Date.parse(trip.startedAt)) /
                1000,
            ),
          ),
          stationarySeconds: Math.round(metrics.stationarySeconds),
          delayMinutes: Math.max(
            0,
            Math.round(
              (metrics.stationarySeconds - trip.stops.length * 20) / 60,
            ),
          ),
          sampleCount: Object.keys(points).length,
        },
      });
      if (bus?.activeTripId === tripId)
        tx.update(busRef, {
          activeTripId: null,
          lastTripId: tripId,
          status: "offline",
        });
    });
    return { tripId, status: "completed" };
  }
  async advanceStop(s: Scope, raw: unknown) {
    requireThat(s.role === "driver", "Driver required.");
    await this.driverEnabled(s);
    const input = z
      .object({
        tripId: id,
        stopId: id,
        status: z.enum(["completed", "skipped"]),
      })
      .strict()
      .parse(raw);
    const ref = this.branch(s).collection("trips").doc(input.tripId);
    await this.db.runTransaction(async (tx) => {
      const trip = (await tx.get(ref)).data();
      requireThat(
        trip?.driverId === s.uid && trip.status === "in_progress",
        "Assigned active trip required.",
      );
      const bus = (
        await tx.get(this.branch(s).collection("buses").doc(trip.busId))
      ).data();
      requireThat(
        bus?.driverId === s.uid && bus.activeTripId === input.tripId,
        "Bus assignment changed.",
      );
      const states = trip.stopStates ?? {};
      if (states[input.stopId]) {
        requireThat(
          states[input.stopId].status === input.status,
          "Stop already processed differently.",
        );
        return;
      }
      const stops = [...trip.stops].sort((a, b) => a.sequence - b.sequence);
      requireThat(
        stops.find((stop) => !states[stop.stopId])?.stopId === input.stopId,
        "Process stops in route order.",
      );
      tx.update(ref, {
        [`stopStates.${input.stopId}`]: {
          status: input.status,
          at: new Date().toISOString(),
        },
      });
    });
    return { success: true };
  }
  async attendance(s: Scope, input: z.infer<typeof attendanceSchema>) {
    requireThat(s.role === "driver", "Driver required.");
    await this.driverEnabled(s);
    const base = this.branch(s),
      tripRef = base.collection("trips").doc(input.tripId);
    return this.db.runTransaction(async (tx) => {
      const trip = (await tx.get(tripRef)).data();
      requireThat(
        trip?.driverId === s.uid && trip.status === "in_progress",
        "Only an assigned active trip can be marked.",
      );
      const bus = (
        await tx.get(base.collection("buses").doc(trip.busId))
      ).data();
      requireThat(
        bus?.driverId === s.uid && bus.activeTripId === input.tripId,
        "Bus assignment changed.",
      );
      const records = await Promise.all(
        [...new Set(input.studentIds)].map(async (studentId) => {
          const ref = tripRef.collection("attendance").doc(studentId),
            event = tripRef
              .collection("events")
              .doc(`${input.commandId}_${studentId}`);
          const [record, previous] = await Promise.all([
            tx.get(ref),
            tx.get(event),
          ]);
          return { ref, event, data: record.data(), previous: previous.data() };
        }),
      );
      let changed = 0;
      for (const r of records) {
        requireThat(
          r.data && r.data.stopId === input.stopId,
          "Student is not at this trip stop.",
        );
        if (r.previous) {
          requireThat(
            r.previous.to === input.status &&
              r.previous.stopId === input.stopId,
            "Command key reused for different data.",
          );
          continue;
        }
        if (
          !nextAttendance(
            r.data.status,
            input.status,
            trip.type,
            input.bulk,
            input.expectedStatus,
          )
        )
          continue;
        const now = new Date().toISOString();
        const times =
          input.status === "boarded"
            ? { boardedAt: now, deboardedAt: null }
            : input.status === "deboarded"
              ? { boardedAt: r.data.boardedAt, deboardedAt: now }
              : { boardedAt: null, deboardedAt: null };
        tx.update(r.ref, {
          status: input.status,
          ...times,
          markedBy: s.uid,
          markedVia: input.bulk ? "bulk" : "individual",
        });
        tx.create(r.event, {
          ...stamp(s),
          studentId: r.ref.id,
          stopId: input.stopId,
          driverId: s.uid,
          guardianUids: r.data.guardianUids,
          from: r.data.status,
          to: input.status,
          at: now,
          commandId: input.commandId,
        });
        changed++;
      }
      return { changed };
    });
  }
  async review(s: Scope, raw: unknown) {
    requireThat(
      s.role === "transport_admin",
      "Transport administrator required.",
    );
    const input = z
      .object({
        submissionId: id,
        status: z.enum(["approved", "rejected", "needs_changes"]),
        stops: z.unknown(),
        reviewNotes: z.string().max(2000).nullable().optional(),
      })
      .strict()
      .parse(raw);
    const base = this.branch(s),
      ref = base.collection("routeSubmissions").doc(input.submissionId);
    await this.db.runTransaction(async (tx) => {
      const submission = (await tx.get(ref)).data();
      requireThat(
        submission?.status === "pending_approval",
        "Submission already reviewed.",
      );
      const routeId = submission.parentRouteId || `route_${input.submissionId}`;
      const routeRef = base.collection("routes").doc(id.parse(routeId)),
        route = (await tx.get(routeRef)).data();
      if (submission.parentRouteId)
        requireThat(
          route?.driverId === submission.submittedBy,
          "Amendment must reference the driver’s assigned route.",
        );
      const bus = route?.busId
        ? (await tx.get(base.collection("buses").doc(route.busId))).data()
        : null;
      requireThat(
        !bus?.activeTripId,
        "End the active trip before changing its route.",
      );
      const stops = normalizeStops(input.stops, input.submissionId);
      if (input.status === "approved") {
        const polyline = z
          .array(
            z.object({
              lat: z.number().min(-90).max(90),
              lng: z.number().min(-180).max(180),
            }),
          )
          .max(10000)
          .parse(submission.rawPolyline);
        tx.set(routeRef, {
          ...route,
          ...stamp(s),
          schoolId: s.branchId,
          routeId,
          name: submission.routeName,
          polyline: simplifyPolyline(polyline),
          stops,
          routeSetupStatus: route?.routeSetupStatus ?? "stops_added",
          busId: route?.busId ?? null,
          driverId: route?.driverId ?? submission.submittedBy,
        });
      }
      tx.update(ref, {
        status: input.status,
        stops,
        reviewNotes: input.reviewNotes ?? null,
        reviewedBy: s.uid,
        reviewedAt: new Date().toISOString(),
      });
    });
    return { success: true };
  }
  async resolveOverride(s: Scope, raw: unknown) {
    requireThat(
      s.role === "transport_admin",
      "Transport administrator required.",
    );
    const input = z
      .object({ overrideId: id, status: z.enum(["approved", "rejected"]) })
      .strict()
      .parse(raw);
    const base = this.branch(s),
      ref = base.collection("overrides").doc(input.overrideId);
    await this.db.runTransaction(async (tx) => {
      const request = (await tx.get(ref)).data();
      requireThat(request?.status === "pending", "Request is not pending.");
      const student = (
        await tx.get(base.collection("students").doc(request.studentId))
      ).data();
      requireThat(
        student && student.guardianUids.includes(request.parentId),
        "Guardian relationship is no longer valid.",
      );
      const bus = (
        await tx.get(base.collection("buses").doc(student.busId))
      ).data();
      const route = (
        await tx.get(base.collection("routes").doc(bus?.routeId || "_missing"))
      ).data();
      requireThat(
        route?.stops.some(
          (stop: { stopId: string }) => stop.stopId === request.overrideStopId,
        ),
        "Stop is not on the child’s route.",
      );
      tx.update(ref, {
        status: input.status,
        reviewedBy: s.uid,
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
    return { success: true };
  }
}
