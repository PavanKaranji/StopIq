import { transportClaims, withoutTransportClaims } from "../claims";
import { Firestore, DocumentData, FieldValue } from "firebase-admin/firestore";
import { Database } from "firebase-admin/database";
import { Scope, branchPath, id } from "../transport";
import { getAuth } from "firebase-admin/auth";
import { getStorage } from "firebase-admin/storage";
import { z } from "zod";
import { simplifyPolyline } from "../geometry";
import { NotificationService } from "../notifications/service";
import { assertAdmin, pages, day, writeAudit, userIfExists } from "./common";
import { ReportService, storeExport } from "./reports";
import { digest } from "../notifications/domain";
export function expiryOffsets(
  expires: string,
  now: number,
  timeZone = "Asia/Kolkata",
) {
  const difference =
    (Date.parse(expires) - Date.parse(day(now, timeZone))) / 86400000;
  return difference === 30 || difference === 7 ? difference : null;
}
export class LifecycleService {
  constructor(
    readonly db: Firestore,
    readonly rt: Database,
  ) {}
  async expiry(base: string, now = Date.now()) {
    const [, tenantId, , branchId] = base.split("/"),
      n = new NotificationService(this.db, this.rt);
    const timeZone =
      (await this.db.doc(`${base}/config/operations`).get()).data()?.timeZone ??
      "Asia/Kolkata";
    let count = 0;
    for (const collection of ["buses", "drivers"])
      for await (const rows of pages(
        this.db.collection(`${base}/${collection}`),
      ))
        for (const row of rows) {
          const d = row.data();
          for (const field of collection === "buses"
            ? ["insuranceExpiry", "fitnessExpiry", "permitExpiry"]
            : ["licenceExpiry"]) {
            if (!d[field]) continue;
            const days = expiryOffsets(d[field], now, timeZone);
            if (days === null) continue;
            await n.emit(
              {
                ...n.event(
                  {
                    tenantId,
                    branchId,
                    tripId: `expiry_${row.id}`,
                    busId: d.plateNumber ?? d.firstName ?? row.id,
                  },
                  "document_expiring",
                ),
                adminOnly: true,
                message: `${field}: ${d[field]}`,
                eta: days,
              },
              `${field}_${d[field]}_${days}`,
            );
            count++;
          }
        }
    return { reminders: count };
  }
  async retain(base: string, dryRun = true, now = Date.now()) {
    const config =
        (await this.db.doc(`${base}/config/operations`).get()).data() ?? {},
      days = z
        .number()
        .int()
        .min(1)
        .max(3650)
        .parse(config.gpsRetentionDays ?? 90),
      cutoff = new Date(now - days * 86400000).toISOString(),
      tenantId = base.split("/")[1];
    let eligible = 0,
      removed = 0;
    for await (const rows of pages(
      this.db
        .collection(`${base}/trips`)
        .where("status", "==", "completed")
        .where("completedAt", "<", cutoff)
        .orderBy("completedAt"),
    )) {
      for (const row of rows) {
        if (row.data().rawGpsCompactedAt) continue;
        eligible++;
        if (dryRun) continue;
        const root = this.rt.ref(`liveTrips/${tenantId}/${row.id}`),
          raw = (await root.child("points").get()).val() ?? {};
        const points = (Object.values(raw) as DocumentData[])
          .sort((a, b) => a.seq - b.seq)
          .map((p) => ({ lat: p.lat as number, lng: p.lng as number }));
        // Save replay geometry before deleting any raw points; retries are safe after either step.
        const prior = (await row.ref.get()).data();
        if (!prior?.compactedPolyline)
          await row.ref.update({
            compactedPolyline: simplifyPolyline(points),
            compactionPending: true,
          });
        await root.update({
          points: null,
          position: null,
          metrics: null,
          eta: null,
        });
        await row.ref.update({
          rawGpsCompactedAt: now,
          compactionPending: false,
        });
        removed++;
      }
    }
    return { dryRun, retentionDays: days, eligible, removed };
  }
  async privacy(s: Scope, data: unknown) {
    assertAdmin(s);
    const input = z
        .object({
          studentId: id,
          guardianUid: id.optional(),
          action: z.enum(["export", "anonymise"]),
          confirm: z.boolean().default(false),
          requestId: id,
        })
        .strict()
        .parse(data),
      base = branchPath(s),
      ref = this.db.doc(`${base}/students/${input.studentId}`),
      student = (await ref.get()).data();
    const command = this.db.doc(`${base}/privacyCommands/${input.requestId}`);
    const fingerprint = digest({
      studentId: input.studentId,
      guardianUid: input.guardianUid ?? null,
    });
    const priorCommand = (await command.get()).data();
    if (priorCommand && priorCommand.fingerprint !== fingerprint)
      throw Error("Privacy request ID reused");
    const lock = this.db.doc(`${base}/operationLocks/assignment`);
    const lockId = `privacy_${input.requestId}`;
    if (input.action === "anonymise" && priorCommand?.complete) {
      await this.db.runTransaction(async (tx) => {
        if ((await tx.get(lock)).data()?.commandId === lockId) tx.delete(lock);
      });
      return { anonymised: true, erpActionRequired: true };
    }
    if (!student) throw Error("Student not found");
    if (input.guardianUid) {
      if (!priorCommand && !student.guardianUids?.includes(input.guardianUid))
        throw Error("Guardian not linked to student");
      const guardian = await userIfExists(input.guardianUid);
      const guardianClaims = transportClaims(guardian?.customClaims);
      if (
        guardianClaims.role &&
        (guardianClaims.role !== "parent" ||
          guardianClaims.tenantId !== s.tenantId ||
          guardianClaims.branchId !== s.branchId)
      )
        throw Error("Guardian identity scope changed");
      if (input.action === "anonymise") {
        const siblings = await this.db
          .collection(`${base}/students`)
          .where("guardianUids", "array-contains", input.guardianUid)
          .get();
        if (
          siblings.docs.some(
            (d) => d.id !== input.studentId && !d.data().privacySuppressed,
          )
        )
          throw Error(
            "Process the guardian's other linked students first, without guardian deletion",
          );
      }
    }
    if (input.action === "anonymise" && input.confirm)
      await this.db.runTransaction(async (tx) => {
        const existing = (await tx.get(lock)).data();
        if (existing && existing.commandId !== lockId)
          throw Error("Another branch operation requires completion");
        tx.set(lock, { commandId: lockId });
      });
    const trips: DocumentData[] = [],
      eventRefs: FirebaseFirestore.DocumentReference[] = [];
    for await (const rows of pages(this.db.collection(`${base}/trips`))) {
      for (const trip of rows) {
        const attendance = await trip.ref
          .collection("attendance")
          .doc(input.studentId)
          .get();
        if (attendance.exists) {
          if (
            input.action === "anonymise" &&
            ["starting", "in_progress", "closing"].includes(trip.data().status)
          ) {
            if (input.confirm) await lock.delete();
            throw Error("Finish active trip before privacy action");
          }
          trips.push({
            tripId: trip.id,
            attendance: attendance.data(),
            summary: trip.data().summary ?? null,
          });
        }
      }
    }
    if (input.action === "export") {
      const guardians: DocumentData[] = [];
      for (const uid of input.guardianUid
        ? [input.guardianUid]
        : (student.guardianUids ?? [])) {
        const user = this.db.doc(`${base}/users/${uid}`);
        const collections: Record<string, DocumentData[]> = {};
        for (const name of ["devices", "preferences", "inbox"]) {
          collections[name] = [];
          for await (const rows of pages(user.collection(name)))
            collections[name].push(
              ...rows.map((d) => ({ id: d.id, ...d.data() })),
            );
        }
        guardians.push({
          uid,
          profile: (await user.get()).data() ?? {},
          ...collections,
        });
      }
      return storeExport(
        base,
        `privacy_${input.requestId}_${this.db.collection("_ids").doc().id}.json`,
        Buffer.from(JSON.stringify({ student, trips, guardians }, null, 2)),
        "application/json",
      );
    }
    if (!input.confirm)
      return {
        preview: true,
        studentId: input.studentId,
        trips: trips.length,
        guardianUid: input.guardianUid ?? null,
      };
    await command.set(
      {
        fingerprint,
        guardianUids: priorCommand?.guardianUids ?? student.guardianUids ?? [],
        complete: false,
        at: Date.now(),
      },
      { merge: true },
    );
    const pseudonym = `erased_${digest([s.tenantId, input.studentId]).slice(0, 16)}`;
    await this.db
      .doc(`${base}/privacySuppressions/${input.studentId}`)
      .set({ requestId: input.requestId, at: Date.now(), pseudonym });
    await ref.set({
      studentId: input.studentId,
      tenantId: s.tenantId,
      branchId: s.branchId,
      schoolId: s.branchId,
      name: pseudonym,
      displayName: pseudonym,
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
    for (const record of trips) {
      const trip = this.db.doc(`${base}/trips/${record.tripId}`);
      await trip
        .collection("attendance")
        .doc(input.studentId)
        .update({ studentName: pseudonym, photoUrl: null, guardianUids: [] });
      for await (const rows of pages(
        trip.collection("events").where("studentId", "==", input.studentId),
      ))
        for (const e of rows)
          await e.ref.update({ studentId: pseudonym, guardianUids: [] });
      const remaining = (
        await trip.collection("attendance").get()
      ).docs.flatMap((d) => d.data().guardianUids ?? []);
      await trip.update({ guardianUids: [...new Set(remaining)] });
      await this.rt
        .ref(`liveTrips/${s.tenantId}/${record.tripId}/access/guardians`)
        .set(Object.fromEntries(remaining.map((uid: string) => [uid, true])));
      await new ReportService(this.db, this.rt).materialize(
        base,
        record.tripId,
      );
    }
    for await (const rows of pages(
      this.db.collection(`${base}/notificationEvents`),
    )) {
      for (const e of rows) {
        const d = e.data();
        if (
          d.studentIds?.includes(input.studentId) ||
          trips.some((t) => t.tripId === d.tripId)
        ) {
          eventRefs.push(e.ref);
          await e.ref.update({
            studentIds: [],
            message: "",
            privacyRedacted: true,
          });
          for await (const ds of pages(e.ref.collection("deliveries")))
            for (const d of ds) {
              await d.ref.update({
                body: "[redacted]",
                studentIds: [],
                status: "suppressed",
              });
              await this.db.recursiveDelete(d.ref.collection("attempts"));
            }
        }
      }
    }
    const guardians = new Set<string>(
      priorCommand?.guardianUids ?? student.guardianUids ?? [],
    );
    if (input.guardianUid) guardians.add(input.guardianUid);
    for (const uid of guardians) {
      for (const e of eventRefs)
        await this.db.doc(`${base}/users/${uid}/inbox/${e.id}`).delete();
    }
    if (input.guardianUid) {
      const uid = input.guardianUid,
        user = await userIfExists(uid);
      await this.db
        .doc(`guardianAccess/${uid}`)
        .set({ active: false, tenantId: s.tenantId, branchId: s.branchId });
      await this.rt.ref(`guardianAccess/${uid}`).set({ active: false });
      await this.db.recursiveDelete(
        this.db.collection(`${base}/users/${uid}/devices`),
      );
      await this.db.recursiveDelete(
        this.db.collection(`${base}/users/${uid}/preferences`),
      );
      const claims = withoutTransportClaims(user?.customClaims);
      if (user) {
        await getAuth().setCustomUserClaims(uid, claims);
        await getAuth().revokeRefreshTokens(uid);
      }
      await this.db.recursiveDelete(this.db.doc(`${base}/users/${uid}`));
    }
    for (const collection of ["buses", "routes"]) {
      for await (const rows of pages(
        this.db.collection(`${base}/${collection}`),
      )) {
        for (const row of rows) {
          const members = await this.db
            .collection(`${base}/students`)
            .where(collection === "buses" ? "busId" : "routeId", "==", row.id)
            .get();
          await row.ref.update({
            guardianUids: [
              ...new Set(
                members.docs.flatMap((d) => d.data().guardianUids ?? []),
              ),
            ],
          });
        }
      }
    }
    for await (const rows of pages(
      this.db
        .collection(`${base}/overrides`)
        .where("studentId", "==", input.studentId),
    ))
      for (const row of rows)
        await row.ref.set(
          { studentName: pseudonym, parentName: "", reason: "", parentId: "" },
          { merge: true },
        );
    // Cached exports may contain identifying text and are regenerated on demand.
    const bucket = getStorage().bucket(
      process.env.STOPIQ_STORAGE_BUCKET ||
        (process.env.FIREBASE_STORAGE_EMULATOR_HOST
          ? "demo-stopiq.appspot.com"
          : undefined),
    );
    await bucket.deleteFiles({ prefix: `${base}/reports/` });
    await writeAudit(this.db, s, "privacy_anonymised", pseudonym, {
      requestId: input.requestId,
    });
    await command.set(
      { complete: true, guardianUids: FieldValue.delete() },
      { merge: true },
    );
    await lock.delete();
    return { anonymised: true, erpActionRequired: true };
  }
}
