import { onMessagePublished } from "firebase-functions/v2/pubsub";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { getFirestore } from "firebase-admin/firestore";
import { transportRealtime } from "../realtime";
import { z } from "zod";
import { createErpGateway, erpScopeSchema } from "./gateway";
import { ErpSyncService, digest } from "./sync";
import { logger } from "firebase-functions";
const eventSchema = erpScopeSchema.extend({
  eventId: z.string().min(1).max(200),
  entity: z.enum([
    "student",
    "guardian",
    "branch",
    "class",
    "studentTransport",
  ]),
  studentId: z.string().optional(),
});
const service = () => {
  const db = getFirestore("transport");
  return new ErpSyncService(db, transportRealtime(), createErpGateway(db));
};
export const onErpTransportChange = onMessagePublished(
  { topic: "vidyanexus-erp-changes", retry: true, timeoutSeconds: 540 },
  async (event) => {
    let payload: unknown;
    try {
      payload = event.data.message.json;
    } catch {
      payload = null;
    }
    const parsed = eventSchema.safeParse(payload);
    if (!parsed.success) {
      const id = digest(event.id);
      await getFirestore("transport").doc(`erpSyncFailures/${id}`).set({
        status: "invalid_event",
        eventId: event.id,
        reason: "Invalid ERP event envelope",
      });
      logger.error("erp_sync_invalid_event", { deadLetterId: id });
      return;
    }
    const { tenantId, branchId, eventId } = parsed.data;
    const registered = await getFirestore("transport")
      .doc(`erpSyncScopes/${tenantId}_${branchId}`)
      .get();
    if (
      registered.data()?.enabled !== true ||
      registered.data()?.tenantId !== tenantId ||
      registered.data()?.branchId !== branchId
    ) {
      const deadLetterId = digest([tenantId, branchId, eventId]);
      await getFirestore("transport")
        .doc(`erpSyncFailures/${deadLetterId}`)
        .set({
          tenantId,
          branchId,
          eventId,
          status: "unregistered_scope",
          reason: "Register and verify scope before replay",
        });
      logger.error("erp_sync_unregistered_scope", {
        tenantId,
        branchId,
        eventId,
        deadLetterId,
      });
      return;
    }
    await service().reconcile({ tenantId, branchId }, eventId);
  },
);
export const reconcileErpNightly = onSchedule(
  {
    schedule: "every day 02:00",
    timeZone: "Asia/Kolkata",
    timeoutSeconds: 540,
    retryCount: 3,
  },
  async (event) => {
    await service().reconcileRegistered(`nightly:${event.scheduleTime}`);
  },
);
