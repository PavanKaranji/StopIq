import { callableOptions } from "../readiness/controls";
import { getFirestore } from "firebase-admin/firestore";
import { transportRealtime } from "../realtime";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import {
  onDocumentCreated,
  onDocumentUpdated,
  onDocumentWritten,
} from "firebase-functions/v2/firestore";
import { onValueWritten } from "firebase-functions/v2/database";
import { onMessagePublished } from "firebase-functions/v2/pubsub";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { PubSub } from "@google-cloud/pubsub";
import { z, ZodError } from "zod";
import { activeScope } from "../operations/common";
import { NotificationService } from "./service";
import { digest, eventTypes } from "./domain";
import { branchPath } from "../transport";
const service = () =>
  new NotificationService(getFirestore("transport"), transportRealtime());
const topic = "stopiq-notifications";
const publish = (path: string) =>
  new PubSub().topic(topic).publishMessage({ json: { path } });
const base = "tenants/{tenantId}/branches/{branchId}";
const safe = async <T>(fn: () => Promise<T>) => {
  try {
    return await fn();
  } catch (e) {
    if (e instanceof ZodError)
      throw new HttpsError("invalid-argument", "Invalid notification input.");
    throw e;
  }
};
export const registerNotificationDevice = onCall(callableOptions, (req) =>
  safe(async () => service().register(await activeScope(req.auth), req.data)),
);
export const unregisterNotificationDevice = onCall(callableOptions, (req) =>
  safe(async () => service().unregister(await activeScope(req.auth), req.data)),
);
export const sendAdminBroadcast = onCall(callableOptions, (req) =>
  safe(async () =>
    service().broadcast(
      await activeScope(req.auth, "transport_admin"),
      req.data,
    ),
  ),
);
export const raiseTransportSos = onCall(callableOptions, (req) =>
  safe(async () => service().sos(await activeScope(req.auth), req.data)),
);
export const onNotificationTrip = onDocumentWritten(
  { database: "transport", document: `${base}/trips/{tripId}`, retry: true },
  async (e) => {
    const after = e.data?.after.data();
    if (after) await service().tripChanged(e.data?.before.data(), after);
  },
);
export const onNotificationAttendance = onDocumentCreated(
  {
    database: "transport",
    document: `${base}/trips/{tripId}/events/{eventId}`,
    retry: true,
  },
  async (e) => {
    const record = e.data?.data(),
      trip = (await e.data?.ref.parent.parent?.get())?.data();
    if (record && trip) await service().attendance(trip, record);
  },
);
export const onNotificationPosition = onValueWritten(
  { ref: "/liveTrips/{tenantId}/{tripId}/position", retry: true },
  async (e) => {
    if (e.data.after.exists())
      await service().position(e.params.tenantId, e.params.tripId);
  },
);
export const onNotificationEta = onValueWritten(
  { ref: "/liveTrips/{tenantId}/{tripId}/eta", retry: true },
  async (e) => {
    if (e.data.after.exists())
      await service().position(e.params.tenantId, e.params.tripId);
  },
);
export const onNotificationRoute = onDocumentUpdated(
  { database: "transport", document: `${base}/routes/{routeId}`, retry: true },
  async (e) => {
    const before = e.data?.before.data(),
      after = e.data?.after.data();
    if (
      before &&
      after &&
      digest([before.stops, before.polyline, before.busId]) !==
        digest([after.stops, after.polyline, after.busId])
    )
      await service().routeChanged(
        e.params.tenantId,
        e.params.branchId,
        e.params.routeId,
        e.id,
      );
  },
);
export const publishNotificationEvent = onDocumentCreated(
  {
    database: "transport",
    document: `${base}/notificationEvents/{eventKey}`,
    retry: true,
  },
  async (e) => {
    if (e.data) await publish(e.data.ref.path);
  },
);
export const publishNotificationDelivery = onDocumentCreated(
  {
    database: "transport",
    document: `${base}/notificationEvents/{eventKey}/deliveries/{deliveryId}`,
    retry: true,
  },
  async (e) => {
    if (e.data) await publish(e.data.ref.path);
  },
);
export const deliverNotification = onMessagePublished(
  { topic, retry: true, timeoutSeconds: 540 },
  async (e) => {
    let payload: unknown;
    try {
      payload = e.data.message.json;
    } catch {
      payload = null;
    }
    const input = z
      .object({
        path: z
          .string()
          .regex(
            /^tenants\/[A-Za-z0-9_-]+\/branches\/[A-Za-z0-9_-]+\/notificationEvents\/[a-f0-9]{64}(\/deliveries\/[a-f0-9]{64})?$/,
          ),
      })
      .safeParse(payload);
    if (!input.success) {
      await service()
        .db.doc(`notificationDeadLetters/${digest(e.id)}`)
        .set({ reason: "Invalid queue envelope", at: Date.now() });
      return;
    }
    if (input.data.path.includes("/deliveries/"))
      await service().send(input.data.path);
    else await service().prepare(input.data.path);
  },
);
export const notificationMaintenance = onSchedule(
  { schedule: "every 1 minutes", timeoutSeconds: 540, retryCount: 3 },
  async () => {
    const s = service();
    await s.stale();
    const rows = await s.db
      .collectionGroup("deliveries")
      .where("status", "in", ["pending", "retry", "sending"])
      .get();
    for (const d of rows.docs) {
      if (!d.ref.path.includes("/notificationEvents/")) continue;
      const data = d.data();
      if (data.status === "sending" && data.leaseAt < Date.now() - 600000) {
        await s.db.runTransaction(async (tx) => {
          const current = (await tx.get(d.ref)).data();
          if (
            current?.status === "sending" &&
            current.leaseAt < Date.now() - 600000
          ) {
            tx.update(d.ref, {
              status: "dead",
              failed: 1,
              errors: ["Ambiguous send after worker interruption"],
              updatedAt: Date.now(),
            });
            tx.set(s.db.doc(`notificationDeadLetters/${digest(d.ref.path)}`), {
              deliveryPath: d.ref.path,
              at: Date.now(),
              reason: "Ambiguous send; inspect before manual recovery",
            });
          }
        });
        await s.audit(data.eventPath);
      } else if (data.status !== "sending" && data.nextAt <= Date.now())
        await publish(d.ref.path);
    }
  },
);

export const saveNotificationPreferences = onCall(callableOptions, (req) =>
  safe(async () => {
    const scope = await activeScope(req.auth);
    const clock = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
    const input = z
      .object({
        language: z.enum(["en", "kn"]),
        events: z
          .partialRecord(z.enum(eventTypes), z.boolean())
          .refine((v) =>
            Object.keys(v).every((k) =>
              eventTypes.includes(k as (typeof eventTypes)[number]),
            ),
          ),
        mutedChildren: z.array(z.string().max(128)).max(300),
        quiet: z.object({
          enabled: z.boolean(),
          start: clock,
          end: clock,
          timeZone: z.string().refine((v) => {
            try {
              new Intl.DateTimeFormat("en", { timeZone: v });
              return true;
            } catch {
              return false;
            }
          }),
        }),
      })
      .strict()
      .parse(req.data);
    await service()
      .db.doc(
        `${branchPath(scope)}/users/${scope.uid}/preferences/notifications`,
      )
      .set(input);
    return { saved: true };
  }),
);
export const reportTripDelay = onCall(callableOptions, (req) =>
  safe(async () => {
    const s = await activeScope(req.auth, "driver"),
      input = z
        .object({
          tripId: z.string().regex(/^[A-Za-z0-9_-]{1,128}$/),
          delayMinutes: z.number().int().min(1).max(180),
          message: z.string().max(500),
        })
        .strict()
        .parse(req.data);
    const svc = service(),
      trip = (
        await svc.db.doc(`${branchPath(s)}/trips/${input.tripId}`).get()
      ).data();
    if (!trip || trip.status !== "in_progress" || trip.driverId !== s.uid)
      throw new HttpsError(
        "permission-denied",
        "Assigned active trip required.",
      );
    await svc.emit({
      ...svc.event(trip, "trip_delayed"),
      message: `Driver reports ${input.delayMinutes} min: ${input.message}`,
    });
    return { queued: true };
  }),
);
