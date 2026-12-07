import { onCall, HttpsError } from "firebase-functions/v2/https";
import { getFirestore, Firestore } from "firebase-admin/firestore";
import { getAuth, Auth } from "firebase-admin/auth";
import type { Database } from "firebase-admin/database";
import { z } from "zod";
import { activeScope } from "../operations/common";
import { callableOptions } from "../readiness/controls";
import { transportRealtime } from "../realtime";
import { scopeFor } from "../transport";
import { withoutTransportClaims } from "../claims";
import { assertBridgeAccess } from "./bridge";
const input = z
  .object({
    uid: z
      .string()
      .startsWith("vn_")
      .regex(/^[A-Za-z0-9_-]{1,128}$/),
    reason: z.enum(["safety", "access_compromised", "staff_revoked", "other"]),
  })
  .strict();
/** Local Firebase cutoff; never waits for ERP or the outbox. Retries finish partial provider failures. */
export async function emergencyRevoke(
  db: Firestore,
  rt: Database,
  auth: Auth,
  caller: Parameters<typeof scopeFor>[0],
  data: unknown,
) {
  const s = scopeFor(caller, "transport_admin");
  await assertBridgeAccess(db, caller!);
  const parsed = input.safeParse(data);
  if (!parsed.success)
    throw new HttpsError(
      "invalid-argument",
      "Expected uid and a supported reason code.",
    );
  const { uid, reason } = parsed.data;
  const ref = db.doc(`transportEmergencyRevocations/${uid}`),
    grant = db.doc(`bridgeAccess/${uid}`);
  await db.runTransaction(async (tx) => {
    const [old, access, identity] = await Promise.all([
      tx.get(ref),
      tx.get(grant),
      tx.get(db.doc(`erpBridgeIdentities/${uid}`)),
    ]);
    const target = old.data() ?? access.data() ?? identity.data() ?? {};
    if (target.tenantId !== s.tenantId || target.branchId !== s.branchId)
      throw new HttpsError(
        "permission-denied",
        "Target must belong to your tenant and branch.",
      );
    tx.set(ref, {
      tenantId: s.tenantId,
      branchId: s.branchId,
      uid,
      actorUid: old.data()?.actorUid ?? s.uid,
      reason: old.data()?.reason ?? reason,
      createdAt: old.data()?.createdAt ?? Date.now(),
      status: "blocking",
    });
    tx.set(
      grant,
      {
        tenantId: s.tenantId,
        branchId: s.branchId,
        active: false,
        grantId: "emergency-revoked",
        expiresAt: 0,
      },
      { merge: true },
    );
  });
  const revoke = async (id: string) => {
    try {
      await auth.revokeRefreshTokens(id);
    } catch (e) {
      if ((e as { code?: string }).code !== "auth/user-not-found") throw e;
    }
  };
  // Start all provider cutoffs even if Auth lookup or linked-phone lookup fails.
  const tasks = [
    rt
      .ref(`transportEmergencyRevocations/${uid}`)
      .set({ tenantId: s.tenantId, branchId: s.branchId, blocked: true }),
    rt
      .ref(`bridgeAccess/${uid}`)
      .update({ active: false, grantId: "emergency-revoked", expiresAt: 0 }),
    (async () => {
      try {
        const user = await auth.getUser(uid);
        await auth.setCustomUserClaims(
          uid,
          withoutTransportClaims(user.customClaims),
        );
      } catch (e) {
        if ((e as { code?: string }).code !== "auth/user-not-found") throw e;
      }
    })(),
    revoke(uid),
    (async () => {
      const phone = (await db.doc(`erpPhoneSessions/${uid}`).get()).data()
        ?.phoneUid;
      if (typeof phone === "string") await revoke(phone);
    })(),
  ];
  const results = await Promise.allSettled(tasks);
  if (results.some((r) => r.status === "rejected"))
    throw new HttpsError(
      "unavailable",
      "Cutoff partially applied; retry this same target. The persistent block remains.",
    );
  const completedAt = Date.now();
  await ref.update({ status: "complete", completedAt });
  return { uid, revoked: true, completedAt };
}
export const transportEmergencyRevoke = onCall(callableOptions, async (req) => {
  if (process.env.STOPIQ_ACCESS_ENABLED !== "true")
    throw new HttpsError(
      "failed-precondition",
      "Transport access is disabled.",
    );
  await activeScope(req.auth, "transport_admin");
  return emergencyRevoke(
    getFirestore("transport"),
    transportRealtime(),
    getAuth(),
    req.auth,
    req.data,
  );
});
