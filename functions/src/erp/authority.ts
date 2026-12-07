import type { Firestore } from "firebase-admin/firestore";
import { transportClaims } from "../claims";
/** Notification eligibility is ERP identity authority, not an app's five-minute access lease. */
export async function notificationAuthority(
  db: Firestore,
  uid: string,
  legacy: Record<string, unknown> = {},
): Promise<Record<string, unknown>> {
  if ((await db.doc(`transportEmergencyRevocations/${uid}`).get()).exists)
    return {};
  if (!uid.startsWith("vn_")) return transportClaims(legacy);
  const state = (await db.doc(`erpBridgeIdentities/${uid}`).get()).data();
  return state?.active === true ? state : {};
}
