import { createHash, randomUUID } from "node:crypto";
import {
  Firestore,
  FieldValue,
  DocumentReference,
} from "firebase-admin/firestore";
import { Database } from "firebase-admin/database";
import { logger } from "firebase-functions";
import {
  ErpGateway,
  ErpScope,
  ErpStudent,
  erpScopeSchema,
  studentSchema,
  branchSchema,
  classSchema,
} from "./gateway";

export const digest = (value: unknown) =>
  createHash("sha256").update(JSON.stringify(value)).digest("hex");
const canonicalUids = (uids: string[]) => [...new Set(uids)].sort();
export class ErpSyncService {
  constructor(
    readonly db: Firestore,
    readonly realtime: Database,
    readonly gateway: ErpGateway,
  ) {}
  async reconcile(raw: ErpScope, eventId: string) {
    const scope = erpScopeSchema.parse(raw),
      key = digest([scope.tenantId, scope.branchId]);
    const base = this.db.doc(
      `tenants/${scope.tenantId}/branches/${scope.branchId}`,
    );
    const lease = this.db.doc(`erpSyncLeases/${key}`),
      owner = randomUUID();
    const failure = this.db.doc(`erpSyncFailures/${digest([key, eventId])}`);
    let acquired = false,
      changed = 0,
      unchanged = 0;
    const checkLease = async (tx: FirebaseFirestore.Transaction) => {
      const lock = (await tx.get(lease)).data();
      if (lock?.owner !== owner || lock.expiresAt < Date.now())
        throw Error("Sync lease lost; retry required");
    };
    const save = async (
      ref: DocumentReference,
      data: Record<string, unknown>,
    ) => {
      const hash = digest(data);
      const updated = await this.db.runTransaction(async (tx) => {
        await checkLease(tx);
        const current = (await tx.get(ref)).data();
        if (current?.syncHash === hash) return false;
        tx.set(
          ref,
          { ...data, syncHash: hash, syncedAt: FieldValue.serverTimestamp() },
          { merge: true },
        );
        return true;
      });
      if (updated) changed++;
      else unchanged++;
    };
    try {
      await this.db.runTransaction(async (tx) => {
        const previous = (await tx.get(lease)).data();
        if (previous?.expiresAt > Date.now())
          throw Error("Sync already running; retry required");
        tx.set(lease, {
          ...scope,
          owner,
          expiresAt: Date.now() + 9 * 60 * 1000,
        });
      });
      acquired = true;
      logger.info("erp_sync_started", { ...scope, eventId });
      const branch = branchSchema.parse(await this.gateway.getBranch(scope));
      if (
        branch.tenantId !== scope.tenantId ||
        branch.branchId !== scope.branchId
      )
        throw Error("ERP branch scope mismatch");
      const classes = (await this.gateway.getClassList(scope)).map((c) =>
        classSchema.parse(c),
      );
      if (
        classes.some(
          (c) => c.tenantId !== scope.tenantId || c.branchId !== scope.branchId,
        )
      )
        throw Error("ERP class scope mismatch");
      const students: ErpStudent[] = [],
        seen = new Set<string>(),
        cursors = new Set<string>();
      let cursor: string | undefined;
      let pageCount = 0;
      do {
        if (++pageCount > 1000) throw Error("ERP pagination limit exceeded");
        const page = await this.gateway.getStudentsByBranch(scope, cursor);
        for (const value of page.students) {
          const s = studentSchema.parse(value);
          if (
            s.tenantId !== scope.tenantId ||
            s.branchId !== scope.branchId ||
            seen.has(s.studentId)
          )
            throw Error("ERP student scope or pagination conflict");
          seen.add(s.studentId);
          students.push(s);
        }
        cursor = page.nextCursor ?? undefined;
        if (cursor) {
          if (cursors.has(cursor))
            throw Error("ERP pagination did not advance");
          cursors.add(cursor);
        }
      } while (cursor);
      const routes = await base.collection("routes").get(),
        buses = await base.collection("buses").get();
      const snapshots = new Map<string, Record<string, unknown>>();
      for (const student of students) {
        const guardians = canonicalUids(
          await this.gateway.getGuardiansForStudent(scope, student.studentId),
        );
        if (
          guardians.some(
            (uid) => !uid || uid.length > 128 || /[.#$[\]/]/.test(uid),
          )
        )
          throw Error("Unsupported guardian UID for RTDB membership");
        const classroom = classes.find((c) => c.classId === student.classId);
        if (!classroom) throw Error("ERP class not found");
        const link =
          student.active && student.transport?.status === "active"
            ? student.transport
            : null;
        const route = link
          ? routes.docs.find((r) => r.id === link.routeId)?.data()
          : null;
        const bus = route
          ? buses.docs.find((b) => b.id === route.busId)?.data()
          : null;
        if (
          link &&
          (!route ||
            !bus ||
            bus.routeId !== link.routeId ||
            !bus.driverId ||
            !route.stops.some(
              (s: { stopId: string }) => s.stopId === link.pickupStopId,
            ) ||
            !route.stops.some(
              (s: { stopId: string }) => s.stopId === link.dropStopId,
            ))
        )
          throw Error(
            "Transport link needs a valid bus, driver and route stops",
          );
        snapshots.set(student.studentId, {
          ...scope,
          schoolId: scope.branchId,
          studentId: student.studentId,
          displayName: student.displayName,
          name: student.displayName,
          class: classroom.name,
          classId: student.classId,
          photoUrl: student.photoUrl,
          guardianUids: link ? guardians : [],
          parentId: link ? (guardians[0] ?? "") : "",
          busId: bus?.busId ?? "",
          driverId: bus?.driverId ?? "",
          routeId: link?.routeId ?? "",
          stopId: link?.pickupStopId ?? "",
          defaultStopId: link?.pickupStopId ?? "",
          pickupStopId: link?.pickupStopId ?? "",
          dropStopId: link?.dropStopId ?? "",
          academicYearId: link?.academicYearId ?? "",
          active: !!link,
          source: "vidyanexus",
          sourceRevision: student.revision,
        });
      }
      const finalBranch = await this.gateway.getBranch(scope);
      if (finalBranch.revision !== branch.revision)
        throw Error("ERP branch changed during snapshot read; retry required");
      for (const [studentId, data] of snapshots) {
        const suppressed = (
          await base.collection("privacySuppressions").doc(studentId).get()
        ).data();
        if (suppressed)
          snapshots.set(studentId, {
            ...data,
            name: suppressed.pseudonym,
            displayName: suppressed.pseudonym,
            photoUrl: null,
            guardianUids: [],
            parentId: "",
            active: false,
            routeId: "",
            busId: "",
            driverId: "",
            stopId: "",
            pickupStopId: "",
            dropStopId: "",
            defaultStopId: "",
            class: "",
            classId: "",
            privacySuppressed: true,
          });
      }
      const existing = await base.collection("students").get();
      const trips = await base.collection("trips").get();
      const tripGuardians = new Map<string, string[]>();
      for (const trip of trips.docs) {
        const rows = await trip.ref.collection("attendance").get();
        tripGuardians.set(
          trip.id,
          canonicalUids(
            rows.docs.flatMap(
              (row) => (snapshots.get(row.id)?.guardianUids ?? []) as string[],
            ),
          ),
        );
      }
      // Fail closed for live readers during ACL refresh; retry reconstitutes valid grants.
      for (const trip of trips.docs.filter((t) =>
        ["starting", "in_progress", "closing"].includes(t.data().status),
      )) {
        await this.realtime
          .ref(`liveTrips/${scope.tenantId}/${trip.id}/access`)
          .transaction((old) =>
            old == null
              ? null
              : old &&
                  old.status === "active" &&
                  JSON.stringify(Object.keys(old.guardians ?? {}).sort()) !==
                    JSON.stringify(tripGuardians.get(trip.id))
                ? { ...old, guardians: {} }
                : undefined,
          );
      }
      await save(base, {
        ...scope,
        name: branch.name,
        sourceRevision: branch.revision,
      });
      for (const [studentId, data] of snapshots)
        await save(base.collection("students").doc(studentId), data);
      for (const old of existing.docs.filter((d) => !snapshots.has(d.id))) {
        const d = old.data();
        const tombstone = {
          ...scope,
          schoolId: scope.branchId,
          studentId: old.id,
          displayName: d.displayName ?? d.name ?? "",
          name: d.name ?? "",
          class: d.class ?? "",
          classId: d.classId ?? "",
          photoUrl: null,
          guardianUids: [],
          parentId: "",
          busId: "",
          driverId: "",
          routeId: "",
          stopId: "",
          defaultStopId: "",
          pickupStopId: "",
          dropStopId: "",
          academicYearId: "",
          active: false,
          source: "vidyanexus",
          sourceRevision: branch.revision,
        };
        await save(old.ref, tombstone);
      }
      for (const collection of [buses, routes])
        for (const document of collection.docs) {
          const field = collection === buses ? "busId" : "routeId";
          const guardians = canonicalUids(
            [...snapshots.values()]
              .filter((s) => s[field] === document.id)
              .flatMap((s) => s.guardianUids as string[]),
          );
          await this.db.runTransaction(async (tx) => {
            await checkLease(tx);
            const d = (await tx.get(document.ref)).data();
            if (JSON.stringify(d?.guardianUids) !== JSON.stringify(guardians))
              tx.update(document.ref, { guardianUids: guardians });
          });
        }
      // Refresh historical as well as active child-bearing records after guardian changes/deletion.
      for (const trip of trips.docs) {
        const rows = await trip.ref.collection("attendance").get();
        const perStudent = new Map(
          rows.docs.map((d) => [
            d.id,
            (snapshots.get(d.id)?.guardianUids ?? []) as string[],
          ]),
        );
        const guardians = canonicalUids([...perStudent.values()].flat());
        const updates: [DocumentReference, string[]][] = [
          [trip.ref, guardians],
        ];
        for (const row of rows.docs)
          updates.push([row.ref, perStudent.get(row.id)!]);
        for (const child of ["events", "etas", "geofenceEvents"])
          for (const document of (await trip.ref.collection(child).get())
            .docs) {
            const data = document.data();
            const uids = data.studentId
              ? (perStudent.get(data.studentId) ?? [])
              : canonicalUids(
                  rows.docs
                    .filter((r) => r.data().stopId === data.stopId)
                    .flatMap((r) => perStudent.get(r.id) ?? []),
                );
            updates.push([document.ref, uids]);
          }
        for (const [ref, uids] of updates)
          await this.db.runTransaction(async (tx) => {
            await checkLease(tx);
            const current = (await tx.get(ref)).data();
            if (JSON.stringify(current?.guardianUids) !== JSON.stringify(uids))
              tx.update(ref, { guardianUids: uids });
          });
        await this.realtime
          .ref(`liveTrips/${scope.tenantId}/${trip.id}/access`)
          .transaction((old) =>
            old == null
              ? null
              : old &&
                  old.status === "active" &&
                  JSON.stringify(Object.keys(old.guardians ?? {}).sort()) !==
                    JSON.stringify(guardians)
                ? {
                    ...old,
                    guardians: Object.fromEntries(
                      guardians.map((uid) => [uid, true]),
                    ),
                  }
                : undefined,
          );
      }
      if ((await failure.get()).exists)
        await failure.set(
          { status: "resolved", resolvedAt: FieldValue.serverTimestamp() },
          { merge: true },
        );
      await base
        .collection("systemHealth")
        .doc("sync")
        .set({ lastSyncAt: Date.now(), status: "ok" });
      logger.info("erp_sync_completed", {
        ...scope,
        eventId,
        students: students.length,
        changed,
        unchanged,
      });
      return { students: students.length, changed, unchanged };
    } catch {
      // No child names, photos or raw ERP payloads in logs/dead letters.
      const reason = "erp_sync_failed";
      await failure.set(
        {
          ...scope,
          eventId,
          status: "pending",
          reason,
          attempts: FieldValue.increment(1),
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      logger.error("erp_sync_failed", {
        ...scope,
        eventId,
        deadLetterId: failure.id,
        reason,
      });
      throw Error("ERP sync failed; inspect the scoped dead-letter ID");
    } finally {
      if (acquired)
        await this.db.runTransaction(async (tx) => {
          if ((await tx.get(lease)).data()?.owner === owner) tx.delete(lease);
        });
    }
  }
  async reconcileRegistered(eventId: string) {
    const scopes = await this.db
      .collection("erpSyncScopes")
      .where("enabled", "==", true)
      .get();
    const failures: string[] = [];
    for (const document of scopes.docs) {
      const { tenantId, branchId } = document.data();
      try {
        await this.reconcile(
          { tenantId, branchId },
          `${eventId}:${document.id}`,
        );
      } catch {
        failures.push(document.id);
      }
    }
    if (failures.length)
      throw Error(
        `ERP reconciliation failed for ${failures.length} registered scopes`,
      );
    return { branches: scopes.size };
  }
}
