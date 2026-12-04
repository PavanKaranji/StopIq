import { tenantLiveSending } from "../readiness/controls";
import { notificationAuthority } from "../erp/authority";
import { Firestore, DocumentData, FieldValue } from "firebase-admin/firestore";
import { Database } from "firebase-admin/database";
import { getAuth } from "firebase-admin/auth";
import { getMessaging, MulticastMessage } from "firebase-admin/messaging";
import { logger } from "firebase-functions";
import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import { Scope, branchPath, id } from "../transport";
import { getHaversineDistance } from "../eta_helper";
import {
  defaults,
  detectStop,
  DetectionState,
  digest,
  DomainEvent,
  eventKey,
  EventType,
  Preferences,
  recipients,
  render,
  safety,
  scheduledDelay,
  Student,
  Thresholds,
} from "./domain";
async function notificationUser(uid: string) {
  try {
    return await getAuth().getUser(uid);
  } catch (e) {
    if ((e as { code?: string }).code === "auth/user-not-found") return null;
    throw e;
  }
}
const liveSender = (message: MulticastMessage) =>
  getMessaging().sendEachForMulticast(message);
const path = (t: string, b: string) => `tenants/${t}/branches/${b}`;
export const configSchema = z.object({
  approachMinutes: z.number().min(1).max(30),
  approachRadius: z.number().min(50).max(3000),
  arrivalRadius: z.number().min(10).max(200),
  exitMargin: z.number().min(10).max(500),
  delayMinutes: z.number().min(1).max(120),
  staleMinutes: z.number().min(1).max(60),
  timeZone: z.string().refine((v) => {
    try {
      new Intl.DateTimeFormat("en", { timeZone: v });
      return true;
    } catch {
      return false;
    }
  }),
});
export class NotificationService {
  constructor(
    readonly db: Firestore,
    readonly rt: Database,
  ) {}
  async emit(
    input: Omit<DomainEvent, "key" | "createdAt">,
    discriminator = "",
  ) {
    const key = eventKey(
      input.tenantId,
      input.branchId,
      input.tripId,
      input.stopId,
      input.type,
      discriminator,
    );
    const ref = this.db.doc(
      `${path(input.tenantId, input.branchId)}/notificationEvents/${key}`,
    );
    await this.db.runTransaction(async (tx) => {
      if (!(await tx.get(ref)).exists)
        tx.create(ref, {
          ...input,
          key,
          createdAt: Date.now(),
          status: "pending",
          recipientsCount: 0,
          deliveredCount: 0,
          failedCount: 0,
          tokensPruned: 0,
        });
    });
    logger.info("notification_event", {
      tenantId: input.tenantId,
      branchId: input.branchId,
      tripId: input.tripId,
      eventKey: key,
      type: input.type,
    });
    return key;
  }
  event(
    trip: DocumentData,
    type: EventType,
    stopId = "",
    studentIds: string[] = [],
  ): Omit<DomainEvent, "key" | "createdAt"> {
    return {
      tenantId: trip.tenantId,
      branchId: trip.branchId,
      tripId: trip.tripId,
      routeId: trip.routeId ?? "",
      busId: trip.busId ?? "",
      stopId,
      stopName:
        trip.stops?.find((s: DocumentData) => s.stopId === stopId)?.name ?? "",
      type,
      studentIds,
      eta: 0,
      message: "",
      adminOnly: type === "driver_stale" || type === "sos_alert",
    };
  }
  async tripChanged(before: DocumentData | undefined, trip: DocumentData) {
    if (trip.migratedHistory === true) return;
    if (trip.status === "in_progress" && before?.status !== "in_progress")
      await this.emit(this.event(trip, "trip_started"));
    if (trip.status === "completed" && before?.status !== "completed")
      await this.emit(this.event(trip, "trip_ended"));
  }
  async attendance(trip: DocumentData, record: DocumentData) {
    if (trip.migratedHistory === true) return;
    if (!["boarded", "deboarded"].includes(record.to)) return;
    // A bulk command groups siblings; separate commands remain separate boarding facts.
    const records = await this.db
      .collection(
        `${path(trip.tenantId, trip.branchId)}/trips/${trip.tripId}/events`,
      )
      .where("commandId", "==", record.commandId)
      .get();
    const ids = records.docs
      .map((d) => d.data())
      .filter((d) => d.to === record.to && d.stopId === record.stopId)
      .map((d) => d.studentId as string);
    await this.emit(
      this.event(
        trip,
        record.to === "boarded" ? "student_boarded" : "student_dropped",
        record.stopId,
        ids,
      ),
      record.commandId,
    );
  }
  async thresholds(trip: DocumentData): Promise<Thresholds> {
    const [tenant, route] = await Promise.all([
      this.db.doc(`tenants/${trip.tenantId}/notificationConfig/default`).get(),
      this.db
        .doc(
          `${path(trip.tenantId, trip.branchId)}/config/notifications_${trip.routeId}`,
        )
        .get(),
    ]);
    return configSchema.parse({
      ...defaults,
      ...tenant.data(),
      ...route.data(),
    });
  }
  async position(tenantId: string, tripId: string) {
    const root = this.rt.ref(`liveTrips/${tenantId}/${tripId}`);
    const [access, position, eta, points] = await Promise.all([
      root.child("access").get(),
      root.child("position").get(),
      root.child("eta").get(),
      root
        .child("points")
        .orderByChild("capturedAt")
        .startAt(Date.now() - 60000)
        .limitToLast(600)
        .get(),
    ]);
    const live = {
      access: access.val(),
      position: position.val(),
      eta: eta.val(),
      points: points.val(),
    };
    if (
      live?.access?.status !== "active" ||
      !live.position ||
      Date.now() - live.position.capturedAt > 60000
    )
      return;
    const base = path(tenantId, live.access.branchId),
      trip = (await this.db.doc(`${base}/trips/${tripId}`).get()).data();
    if (!trip || trip.status !== "in_progress") return;
    const c = await this.thresholds(trip),
      rows = await this.db
        .collection(`${base}/trips/${tripId}/attendance`)
        .get();
    await this.emit(this.event(trip, "trip_started"));
    for (const stop of trip.stops as DocumentData[]) {
      if (trip.stopStates?.[stop.stopId]) continue;
      const eta = live.eta?.stops?.[stop.stopId];
      const stateRef = this.db.doc(
        `${base}/notificationDetection/${digest([tripId, stop.stopId])}`,
      );
      const result = await this.db.runTransaction(async (tx) => {
        const old = (await tx.get(stateRef)).data() ?? {};
        if ((old.seq ?? 0) >= live.position.seq) return [] as EventType[];
        const pending = (
          Object.values(
            live.points ?? { latest: live.position },
          ) as DocumentData[]
        )
          .filter(
            (p) =>
              p.seq > (old.seq ?? 0) &&
              p.seq <= live.position.seq &&
              Date.now() - p.capturedAt <= 60000,
          )
          .sort((a, b) => a.seq - b.seq);
        let state = old as DetectionState;
        const events: EventType[] = [];
        for (const p of pending) {
          const result = detectStop(
            state,
            getHaversineDistance(p.lat, p.lng, stop.lat, stop.lng),
            p.seq === live.position.seq
              ? (eta?.etaMinutes ?? Infinity)
              : Infinity,
            c,
          );
          state = result.state;
          events.push(...result.events);
        }
        const result = { state, events };
        // State and domain outbox commit together: a crash cannot lose a crossing.
        const ids = rows.docs
          .map((d) => d.data())
          .filter((d) => d.stopId === stop.stopId)
          .map((d) => d.studentId);
        for (const type of result.events) {
          const e = {
              ...this.event(trip, type, stop.stopId, ids),
              eta: eta?.etaMinutes ?? 0,
            },
            key = eventKey(tenantId, trip.branchId, tripId, stop.stopId, type);
          tx.create(this.db.doc(`${base}/notificationEvents/${key}`), {
            ...e,
            key,
            createdAt: Date.now(),
            status: "pending",
            recipientsCount: 0,
            deliveredCount: 0,
            failedCount: 0,
            tokensPruned: 0,
          });
        }
        tx.set(stateRef, { ...result.state, seq: live.position.seq });
        return result.events;
      });
      void result;
      if (
        eta &&
        scheduledDelay(
          trip.startedAt,
          stop.scheduledTime,
          eta.etaSeconds,
          Date.now(),
          c.timeZone,
        ) > c.delayMinutes
      ) {
        await this.emit({
          ...this.event(trip, "trip_delayed"),
          message: `${Math.round(scheduledDelay(trip.startedAt, stop.scheduledTime, eta.etaSeconds, Date.now(), c.timeZone))} min`,
        });
      }
    }
  }
  async routeChanged(
    tenantId: string,
    branchId: string,
    routeId: string,
    revision: string,
  ) {
    const base = path(tenantId, branchId),
      students = await this.db
        .collection(`${base}/students`)
        .where("routeId", "==", routeId)
        .get();
    await this.emit(
      {
        ...this.event(
          {
            tenantId,
            branchId,
            tripId: `route_${routeId}`,
            routeId,
            busId: students.docs[0]?.data().busId ?? "",
          },
          "route_changed",
        ),
        studentIds: students.docs.map((d) => d.id),
      },
      revision,
    );
  }
  async register(s: Scope, data: unknown) {
    const input = z
      .object({
        deviceId: id,
        token: z.string().min(10).max(4096),
        platform: z.enum(["android", "ios", "web", "macos"]),
        appVersion: z.string().max(60),
        locale: z.string().max(30),
      })
      .strict()
      .parse(data);
    const ref = this.db.doc(
        `${branchPath(s)}/users/${s.uid}/devices/${input.deviceId}`,
      ),
      owner = this.db.doc(`notificationTokenOwners/${digest(input.token)}`);
    await this.db.runTransaction(async (tx) => {
      const [ownerSnap, deviceSnap] = await Promise.all([
        tx.get(owner),
        tx.get(ref),
      ]);
      const old = ownerSnap.data(),
        device = deviceSnap.data();
      const previousOwner =
        old?.path && old.path !== ref.path
          ? await tx.get(this.db.doc(old.path))
          : null;
      const oldIndex =
        device?.token && device.token !== input.token
          ? await tx.get(
              this.db.doc(`notificationTokenOwners/${digest(device.token)}`),
            )
          : null;
      if (previousOwner?.data()?.token === input.token)
        tx.delete(previousOwner.ref);
      if (oldIndex?.data()?.path === ref.path) tx.delete(oldIndex.ref);
      tx.set(ref, {
        ...input,
        uid: s.uid,
        tenantId: s.tenantId,
        branchId: s.branchId,
        role: s.role,
        lastSeen: Date.now(),
      });
      tx.set(owner, { path: ref.path });
    });
    return { registered: true };
  }
  async unregister(s: Scope, data: unknown) {
    const { deviceId } = z.object({ deviceId: id }).strict().parse(data);
    const ref = this.db.doc(
      `${branchPath(s)}/users/${s.uid}/devices/${deviceId}`,
    );
    await this.db.runTransaction(async (tx) => {
      const device = (await tx.get(ref)).data();
      const index = device?.token
        ? await tx.get(
            this.db.doc(`notificationTokenOwners/${digest(device.token)}`),
          )
        : null;
      tx.delete(ref);
      if (index?.data()?.path === ref.path) tx.delete(index.ref);
    });
    return { removed: true };
  }
  async audience(event: DomainEvent, onlyUid?: string) {
    if ((event as DomainEvent & { privacyRedacted?: boolean }).privacyRedacted)
      return {
        groups: new Map<string, Student[]>(),
        prefs: {} as Record<string, Preferences>,
      };
    const base = path(event.tenantId, event.branchId),
      prefs: Record<string, Preferences> = {};
    if (event.adminOnly) {
      const candidates = await this.db
        .collectionGroup("users")
        .where("tenantId", "==", event.tenantId)
        .where("role", "==", "transport_admin")
        .get();
      const groups = new Map<string, Student[]>();
      for (const u of candidates.docs) {
        if (onlyUid && onlyUid !== u.id) continue;
        const user = await notificationUser(u.id),
          claims = await notificationAuthority(
            this.db,
            u.id,
            user?.customClaims,
          );
        if (
          user &&
          !user.disabled &&
          claims?.tenantId === event.tenantId &&
          claims.role === "transport_admin" &&
          (claims.branchId === event.branchId || claims.tenantAdmin === true)
        )
          groups.set(u.id, []);
      }
      return { groups, prefs };
    }
    let query = this.db
      .collection(`${base}/students`)
      .where("routeId", "==", event.routeId);
    if (event.type === "admin_broadcast" && !event.routeId)
      query = this.db
        .collection(`${base}/students`)
        .where("branchId", "==", event.branchId);
    let all = (await query.get()).docs.map(
      (d) => ({ ...d.data(), studentId: d.id }) as Student,
    );
    if (!["route_changed", "admin_broadcast"].includes(event.type)) {
      const roster = await this.db
        .collection(`${base}/trips/${event.tripId}/attendance`)
        .get();
      const ids = new Set(
        roster.docs
          .filter((d) => !event.stopId || d.data().stopId === event.stopId)
          .map((d) => d.id),
      );
      all = all.filter((s) => ids.has(s.studentId));
    }
    if (event.studentIds.length)
      all = all.filter((s) => event.studentIds.includes(s.studentId));
    if (onlyUid)
      all = all
        .filter((s) => s.guardianUids.includes(onlyUid))
        .map((s) => ({ ...s, guardianUids: [onlyUid] }));
    const uids = [...new Set(all.flatMap((s) => s.guardianUids))];
    await Promise.all(
      uids.map(async (uid) => {
        prefs[uid] =
          (
            await this.db
              .doc(`${base}/users/${uid}/preferences/notifications`)
              .get()
          ).data() ?? {};
      }),
    );
    return { groups: recipients(event, all, prefs, Date.now()), prefs };
  }
  async prepare(eventPath: string) {
    const ref = this.db.doc(eventPath),
      snapshot = await ref.get(),
      event = snapshot.data() as DomainEvent & {
        status: string;
        fanoutStatus?: string;
      };
    if (!event || event.fanoutStatus === "prepared") return;
    const { groups, prefs } = await this.audience(event);
    for (const [uid, students] of groups) {
      const user = await notificationUser(uid),
        claims = await notificationAuthority(this.db, uid, user?.customClaims);
      if (
        !claims ||
        user?.disabled ||
        claims.tenantId !== event.tenantId ||
        (!event.adminOnly &&
          (claims.branchId !== event.branchId || claims.role !== "parent"))
      )
        continue;
      const userPath = `${path(event.tenantId, String(claims.branchId))}/users/${uid}`;
      const p =
        prefs[uid] ??
        (
          await this.db.doc(`${userPath}/preferences/notifications`).get()
        ).data() ??
        {};
      const language = p.language === "kn" ? "kn" : "en";
      const content = render(event.type, language, {
        students: students
          .map((s) => s.displayName ?? s.name ?? s.studentId)
          .join(", "),
        bus: event.busId,
        stop: event.stopName,
        eta: event.eta,
        message: event.message,
      });
      const delivery = this.db.doc(`${ref.path}/deliveries/${digest(uid)}`),
        inbox = this.db.doc(`${userPath}/inbox/${event.key}`);
      await this.db.runTransaction(async (tx) => {
        if ((await tx.get(delivery)).exists) return;
        tx.create(delivery, {
          tenantId: event.tenantId,
          branchId: event.branchId,
          tripId: event.tripId,
          uid,
          userPath,
          eventPath,
          status: "pending",
          attempt: 0,
          nextAt: 0,
          createdAt: Date.now(),
          studentIds: students.map((s) => s.studentId),
          ...content,
        });
        tx.set(inbox, {
          ...event,
          ...content,
          studentIds: students.map((s) => s.studentId),
          read: false,
          createdAt: event.createdAt,
        });
      });
    }
    await ref.update({
      fanoutStatus: "prepared",
      fanoutCompletedAt: FieldValue.serverTimestamp(),
    });
    await this.audit(eventPath);
  }
  async audit(eventPath: string) {
    // Read without locks; publish totals with an optimistic version precondition.
    // Pessimistic event/recipient transactions deadlocked under concurrent fan-out.
    const docs = await this.db.collection(`${eventPath}/deliveries`).get();
    const rows = docs.docs.map((d) => d.data()),
      readAt = docs.readTime;
    const ref = this.db.doc(eventPath);
    for (let attempt = 0; attempt < 10; attempt++) {
      const snapshot = await ref.get(),
        event = snapshot.data();
      if (
        !event ||
        (event.auditReadAt && event.auditReadAt.valueOf() >= readAt.valueOf())
      )
        return;
      const totals = {
        auditReadAt: readAt,
        recipientsCount: rows.length,
        deliveredCount: rows.reduce((n, r) => n + (r.accepted ?? 0), 0),
        failedCount: rows.reduce((n, r) => n + (r.failed ?? 0), 0),
        tokensPruned: rows.reduce((n, r) => n + (r.pruned ?? 0), 0),
        errors: rows.flatMap((r) => r.errors ?? []).slice(0, 100),
        status:
          event?.fanoutStatus === "prepared" &&
          (!event.fanoutCompletedAt ||
            event.fanoutCompletedAt.toMillis() <= readAt.toMillis()) &&
          rows.every((r) => ["done", "dead", "suppressed"].includes(r.status))
            ? "complete"
            : "sending",
        updatedAt: Date.now(),
      };
      try {
        await ref.update(totals, { lastUpdateTime: snapshot.updateTime! });
        return;
      } catch (error) {
        if (
          ![9, 10].includes(Number((error as { code?: number }).code)) ||
          attempt === 9
        )
          throw error;
        await new Promise((resolve) =>
          setTimeout(resolve, 10 + Math.random() * 40),
        );
      }
    }
  }
  async send(
    deliveryPath: string,
    sender = liveSender,
    dryRun = process.env.NOTIFICATIONS_DRY_RUN !== "false" ||
      !!process.env.FIRESTORE_EMULATOR_HOST,
  ) {
    const ref = this.db.doc(deliveryPath);
    const delivery: DocumentData | null = await this.db.runTransaction(
      async (tx) => {
        const d = (await tx.get(ref)).data();
        if (
          !d ||
          !["pending", "retry"].includes(d.status) ||
          d.nextAt > Date.now()
        )
          return null;
        tx.update(ref, {
          status: "sending",
          leaseAt: Date.now(),
          attempt: d.attempt + 1,
        });
        return { ...d, attempt: d.attempt + 1 };
      },
    );
    if (!delivery) {
      const existing = (await ref.get()).data();
      if (
        existing?.eventPath &&
        ["done", "dead", "suppressed"].includes(existing.status)
      )
        await this.audit(existing.eventPath);
      return;
    }
    let sendAttempted = false;
    try {
      const event = (
        await this.db.doc(delivery.eventPath).get()
      ).data() as DomainEvent;
      const { groups } = await this.audience(event, delivery.uid);
      const user = await notificationUser(delivery.uid),
        claims = await notificationAuthority(
          this.db,
          delivery.uid,
          user?.customClaims,
        );
      if (
        !groups.has(delivery.uid) ||
        user?.disabled ||
        claims?.tenantId !== event.tenantId ||
        (!event.adminOnly &&
          (claims?.branchId !== event.branchId || claims?.role !== "parent"))
      ) {
        await ref.update({ status: "suppressed", updatedAt: Date.now() });
        await this.audit(delivery.eventPath);
        return;
      }
      // Re-render after membership/mute changes so queued messages cannot reveal a revoked child's name.
      const pref =
        (
          await this.db
            .doc(`${delivery.userPath}/preferences/notifications`)
            .get()
        ).data() ?? {};
      const students = groups.get(delivery.uid) ?? [];
      const content = render(event.type, pref.language === "kn" ? "kn" : "en", {
        students: students
          .map((s) => s.displayName ?? s.name ?? s.studentId)
          .join(", "),
        bus: event.busId,
        stop: event.stopName,
        eta: event.eta,
        message: event.message,
      });
      const devices = (
        await this.db.collection(`${delivery.userPath}/devices`).get()
      ).docs.filter(
        (d) =>
          d.data().tenantId === event.tenantId &&
          d.data().role === claims?.role &&
          d.data().branchId === claims?.branchId,
      );
      const previous = (delivery.tokenResults ?? {}) as Record<string, string>;
      const targets = [
        ...new Map(devices.map((d) => [d.data().token, d])).values(),
      ].filter(
        (d) =>
          !["accepted", "dry_run", "permanent", "uncertain"].includes(
            previous[digest(d.data().token)],
          ),
      );
      const results = { ...previous };
      let pruned = delivery.pruned ?? 0;
      const errors: string[] = [];
      for (let i = 0; i < targets.length; i += 500) {
        const chunk = targets.slice(i, i + 500),
          tokens = chunk.map((d) => String(d.data().token));
        const category = safety(event.type)
          ? "safety"
          : event.type === "admin_broadcast"
            ? "announcements"
            : "transport";
        const payload: MulticastMessage = {
          tokens,

          data: {
            title: content.title,
            body: content.body,
            category,
            recipientUid: delivery.uid,
            eventKey: event.key,
            type: event.type,
            tripId: event.tripId,
            studentId: students[0]?.studentId ?? "",
            tenantId: event.tenantId,
            branchId: event.branchId,
            routeId: event.routeId,
          },
          android: {
            priority: "high",
            ttl: safety(event.type) ? 14400000 : 1800000,
          },
          apns: {
            headers: { "apns-priority": "10", "apns-collapse-id": event.key },
            payload: {
              aps: {
                alert: content,
                sound: "default",
                badge: 1,
                threadId: event.tripId,
                "interruption-level":
                  safety(event.type) || event.type === "bus_approaching"
                    ? "time-sensitive"
                    : "active",
              },
            },
          },
        };
        if (
          dryRun ||
          (sender === liveSender &&
            !(await tenantLiveSending(this.db, event.tenantId)))
        ) {
          // Store payload for emulator audit; never print raw device tokens.
          await ref
            .collection("attempts")
            .doc(`${delivery.attempt}_${i}`)
            .set({
              payload: { ...payload, tokens: tokens.map(digest) },
              dryRun: true,
              at: Date.now(),
            });
          logger.info("notification_would_send", {
            tenantId: event.tenantId,
            branchId: event.branchId,
            tripId: event.tripId,
            eventKey: event.key,
            recipient: delivery.uid,
            devices: tokens.length,
          });
          tokens.forEach((t) => (results[digest(t)] = "dry_run"));
        } else {
          try {
            sendAttempted = true;
            const response = await sender(payload);
            for (let j = 0; j < response.responses.length; j++) {
              const r = response.responses[j],
                key = digest(tokens[j]),
                code = r.error?.code ?? "unknown";
              if (r.success) results[key] = "accepted";
              else if (
                [
                  "messaging/registration-token-not-registered",
                  "messaging/invalid-registration-token",
                ].includes(code)
              ) {
                results[key] = "permanent";
                errors.push(code);
                await this.db.runTransaction(async (tx) => {
                  const current = await tx.get(chunk[j].ref);
                  if (current.data()?.token === tokens[j]) {
                    tx.delete(chunk[j].ref);
                    pruned++;
                  }
                });
              } else if (
                [
                  "messaging/server-unavailable",
                  "messaging/internal-error",
                  "messaging/quota-exceeded",
                  "messaging/unknown-error",
                ].includes(code)
              ) {
                results[key] = "retry";
                errors.push(code);
              } else {
                results[key] = "permanent";
                errors.push(code);
              }
            }
          } catch {
            // Unknown transport outcome may have reached FCM. Quarantine instead of blindly resending.
            errors.push("Ambiguous FCM transport outcome");
            tokens.forEach((t) => (results[digest(t)] = "uncertain"));
          }
        }
        await ref.update({ tokenResults: results, pruned });
      }
      const retry =
          Object.values(results).includes("retry") && delivery.attempt < 5,
        failed = Object.values(results).filter(
          (v) =>
            ["permanent", "uncertain"].includes(v) || (!retry && v === "retry"),
        ).length;
      const status = retry ? "retry" : failed ? "dead" : "done";
      await ref.update({
        status,
        tokenResults: results,
        accepted: Object.values(results).filter((v) => v === "accepted").length,
        wouldSend: Object.values(results).filter((v) => v === "dry_run").length,
        failed,
        pruned,
        errors,
        nextAt: Date.now() + Math.min(3600000, 60000 * 2 ** delivery.attempt),
        updatedAt: Date.now(),
      });
      if (failed)
        await this.db
          .doc(`notificationDeadLetters/${digest(deliveryPath)}`)
          .set({
            eventKey: event.key,
            deliveryPath,
            errors,
            at: Date.now(),
            reason: "Permanent, exhausted or ambiguous delivery",
          });
      logger.info("notification_delivery", {
        tenantId: event.tenantId,
        branchId: event.branchId,
        tripId: event.tripId,
        eventKey: event.key,
        status,
        accepted: Object.values(results).filter((v) => v === "accepted").length,
        failed,
        wouldSend: Object.values(results).filter((v) => v === "dry_run").length,
      });
    } catch (error) {
      if (!sendAttempted) {
        const exhausted = delivery.attempt >= 5;
        await ref.update({
          status: exhausted ? "dead" : "retry",
          failed: exhausted ? 1 : 0,
          nextAt: Date.now() + 60000 * 2 ** delivery.attempt,
          errors: ["Pre-send dependency failure"],
          updatedAt: Date.now(),
        });
        if (exhausted)
          await this.db
            .doc(`notificationDeadLetters/${digest(deliveryPath)}`)
            .set({
              deliveryPath,
              at: Date.now(),
              reason: "Pre-send retries exhausted",
            });
        await this.audit(delivery.eventPath);
      }
      throw error;
    }
    await this.audit(delivery.eventPath);
  }
  async broadcast(s: Scope, data: unknown) {
    if (s.role !== "transport_admin")
      throw new HttpsError("permission-denied", "Admin required.");
    const input = z
      .object({
        commandId: id,
        scope: z.enum(["route", "branch", "all"]),
        routeId: id.optional(),
        message: z.string().trim().min(1).max(500),
        confirm: z.literal(true),
      })
      .strict()
      .parse(data);
    if (input.scope === "route" && !input.routeId)
      throw new HttpsError("invalid-argument", "Route required.");
    if (
      input.scope === "route" &&
      !(await this.db.doc(`${branchPath(s)}/routes/${input.routeId}`).get())
        .exists
    )
      throw new HttpsError("not-found", "Route not found in your branch.");
    const auth = await getAuth().getUser(s.uid);
    if (input.scope === "all" && auth.customClaims?.tenantAdmin !== true)
      throw new HttpsError(
        "permission-denied",
        "Tenant administrator required for all branches.",
      );
    const cmd = this.db.doc(
        `${branchPath(s)}/broadcastCommands/${input.commandId}`,
      ),
      limit = this.db.doc(`${branchPath(s)}/notificationLimits/broadcast`);
    const fingerprint = digest(input);
    await this.db.runTransaction(async (tx) => {
      const prior = (await tx.get(cmd)).data(),
        last = (await tx.get(limit)).data();
      if (prior) {
        if (prior.fingerprint !== fingerprint)
          throw new HttpsError("already-exists", "Command already used.");
        return;
      }
      if (Date.now() - (last?.at ?? 0) < 60000)
        throw new HttpsError(
          "resource-exhausted",
          "Wait one minute between broadcasts.",
        );
      tx.create(cmd, { fingerprint, at: Date.now(), uid: s.uid });
      tx.set(limit, { at: Date.now() });
    });
    const branches =
      input.scope === "all"
        ? (
            await this.db.collection(`tenants/${s.tenantId}/branches`).get()
          ).docs.map((d) => d.id)
        : [s.branchId];
    for (const branchId of branches)
      await this.emit({
        ...this.event(
          {
            ...s,
            branchId,
            tripId: `broadcast_${input.commandId}`,
            routeId: input.routeId ?? "",
          },
          "admin_broadcast",
        ),
        message: input.message,
      });
    return { queued: true };
  }
  async sos(s: Scope, data: unknown) {
    const input = z
        .object({
          tripId: id,
          message: z.string().trim().min(1).max(500),
          commandId: id,
        })
        .strict()
        .parse(data),
      trip = (
        await this.db.doc(`${branchPath(s)}/trips/${input.tripId}`).get()
      ).data();
    if (
      !trip ||
      trip.status !== "in_progress" ||
      (s.role !== "transport_admin" &&
        !(s.role === "driver" && trip.driverId === s.uid))
    )
      throw new HttpsError(
        "permission-denied",
        "Assigned active trip or branch admin required.",
      );
    const key = await this.emit(
      { ...this.event(trip, "sos_alert"), message: input.message },
      input.commandId,
    );
    return { queued: true, eventKey: key };
  }
  async stale() {
    const scopes = await this.db
      .collection("erpSyncScopes")
      .where("enabled", "==", true)
      .get();
    for (const scope of scopes.docs) {
      const s = scope.data(),
        trips = await this.db
          .collection(`${path(s.tenantId, s.branchId)}/trips`)
          .where("status", "==", "in_progress")
          .get();
      for (const doc of trips.docs) {
        const t = doc.data(),
          p = (
            await this.rt
              .ref(`liveTrips/${s.tenantId}/${doc.id}/position`)
              .get()
          ).val(),
          c = await this.thresholds(t);
        if (
          Date.now() - (p?.capturedAt ?? Date.parse(t.startedAt)) >
          c.staleMinutes * 60000
        )
          await this.emit(this.event(t, "driver_stale"));
      }
    }
  }
}
