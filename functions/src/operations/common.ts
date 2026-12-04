import { Firestore, Query, DocumentData } from "firebase-admin/firestore";
import { getAuth } from "firebase-admin/auth";
import { HttpsError } from "firebase-functions/v2/https";
import { scopeFor, Scope } from "../transport";
export async function activeScope(
  auth: Parameters<typeof scopeFor>[0],
  role?: Scope["role"],
) {
  const s = scopeFor(auth, role);
  await (
    await import("../erp/bridge")
  ).assertBridgeAccess(
    (await import("firebase-admin/firestore")).getFirestore("transport"),
    auth!,
  );
  if (s.role === "driver" || s.role === "parent") {
    const db = (await import("firebase-admin/firestore")).getFirestore(
      "transport",
    );
    if (
      (
        await db
          .doc(
            `${s.role === "driver" ? "driverAccess" : "guardianAccess"}/${s.uid}`,
          )
          .get()
      ).data()?.active === false
    )
      throw new HttpsError("permission-denied", "Transport access revoked.");
  }
  return s;
}
export async function* pages(query: Query<DocumentData>, size = 100) {
  let cursor: FirebaseFirestore.QueryDocumentSnapshot | undefined;
  for (;;) {
    let q = query.limit(size);
    if (cursor) q = q.startAfter(cursor);
    const page = await q.get();
    if (page.empty) return;
    yield page.docs;
    cursor = page.docs[page.docs.length - 1];
    if (page.size < size) return;
  }
}
export const day = (value: string | number | Date, timeZone = "Asia/Kolkata") =>
  new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(value));
export function assertAdmin(s: Scope) {
  if (s.role !== "transport_admin")
    throw new HttpsError("permission-denied", "Branch administrator required.");
}
export async function writeAudit(
  db: Firestore,
  s: Scope,
  action: string,
  subject: string,
  details: Record<string, unknown> = {},
) {
  await db
    .collection(`tenants/${s.tenantId}/branches/${s.branchId}/audit`)
    .add({
      actorUid: s.uid,
      action,
      subject,
      details,
      at: new Date().toISOString(),
    });
}
export async function userIfExists(uid: string) {
  try {
    return await getAuth().getUser(uid);
  } catch (e) {
    if ((e as { code?: string }).code === "auth/user-not-found") return null;
    throw e;
  }
}

export const erpScope = (s: Scope) => ({
  tenantId: s.tenantId,
  branchId: s.branchId,
});
