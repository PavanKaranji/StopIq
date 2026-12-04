// Copy into the existing VidyaNexus identity service. No standalone public callable.
// Call ONLY after the existing ERP authorization guard and relationship lookup succeed.
export type TransportGrant = { tenantId: string; branchId: string; role: "transport_admin" | "driver" | "parent"; guardianOf?: string[] };
export function extendTransportClaims(existing: Record<string, unknown>, verified: TransportGrant) {
  const valid = /^[A-Za-z0-9_-]{1,128}$/;
  if (!valid.test(verified.tenantId) || !valid.test(verified.branchId) ||
      !["transport_admin", "driver", "parent"].includes(verified.role) ||
      (verified.guardianOf ?? []).some(id => !valid.test(id))) throw Error("Invalid verified transport grant");
  const claims = { ...existing, transport: { ...verified, guardianOf: [...new Set(verified.guardianOf ?? [])] } };
  if (new TextEncoder().encode(JSON.stringify(claims)).length > 1000) throw Error("Claims exceed Firebase limit; omit guardianOf hints");
  return claims;
}
export async function grantTransportAccess(
  uid: string,
  // Host guard must derive scope/role/relationships from trusted ERP records, not a request payload.
  authorizeWithExistingErpGuards: (uid: string) => Promise<TransportGrant>,
  auth: { getUser(uid: string): Promise<{customClaims?: Record<string, unknown>}>; setCustomUserClaims(uid: string, claims: Record<string, unknown>): Promise<void> },
) {
  const verified = await authorizeWithExistingErpGuards(uid);
  const user = await auth.getUser(uid);
  await auth.setCustomUserClaims(uid, extendTransportClaims(user.customClaims ?? {}, verified));
  // Host identity writer must serialize all claim updates for this UID (Auth has no CAS).
}
