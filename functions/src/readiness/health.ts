import { Firestore } from "firebase-admin/firestore";
import { Database } from "firebase-admin/database";
import { onCall } from "firebase-functions/v2/https";
import { getFirestore } from "firebase-admin/firestore";
import { transportRealtime } from "../realtime";
import { activeScope, assertAdmin } from "../operations/common";
import { branchPath, Scope } from "../transport";
import { tenantLiveSending, callableOptions } from "./controls";
export async function systemHealth(
  db: Firestore,
  rt: Database,
  s: Scope,
  now = Date.now(),
) {
  assertAdmin(s);
  const base = branchPath(s);
  const [sync, queue, events, trips] = await Promise.all([
    db.doc(`${base}/systemHealth/sync`).get(),
    db
      .collectionGroup("deliveries")
      .where("tenantId", "==", s.tenantId)
      .where("branchId", "==", s.branchId)
      .where("status", "in", ["pending", "retry", "sending"])
      .orderBy("createdAt")
      .limit(501)
      .get(),
    db
      .collection(`${base}/notificationEvents`)
      .where("createdAt", ">=", now - 86400000)
      .orderBy("createdAt", "desc")
      .limit(501)
      .get(),
    db
      .collection(`${base}/trips`)
      .where("status", "==", "in_progress")
      .limit(101)
      .get(),
  ]);
  let staleTrips = 0;
  await Promise.all(
    trips.docs.slice(0, 100).map(async (d) => {
      const p = (
        await rt.ref(`liveTrips/${s.tenantId}/${d.id}/position`).get()
      ).val();
      if (!p || now - (p.capturedAt ?? p.ts ?? 0) > 60000) staleTrips++;
    }),
  );
  return {
    notificationSending: await tenantLiveSending(db, s.tenantId),
    lastSyncAt: sync.data()?.lastSyncAt ?? null,
    backlog: Math.min(queue.size, 500),
    oldestBacklogSeconds: queue.empty
      ? 0
      : Math.max(0, Math.floor((now - queue.docs[0].data().createdAt) / 1000)),
    failedSends24h: events.docs
      .slice(0, 500)
      .reduce((n, d) => n + (d.data().failedCount ?? 0), 0),
    staleTrips,
    truncated: queue.size > 500 || events.size > 500 || trips.size > 100,
    measuredAt: now,
  };
}
export const transportSystemHealth = onCall(callableOptions, async (req) =>
  systemHealth(
    getFirestore("transport"),
    transportRealtime(),
    await activeScope(req.auth, "transport_admin"),
  ),
);
