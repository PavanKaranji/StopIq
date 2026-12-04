/** Namespaced transport claims preserve the host ERP's role/tenant guards. */
export function transportClaims(
  raw: Record<string, unknown> = {},
): Record<string, unknown> {
  if (Object.prototype.hasOwnProperty.call(raw, "transport")) {
    return raw.transport &&
      typeof raw.transport === "object" &&
      !Array.isArray(raw.transport)
      ? (raw.transport as Record<string, unknown>)
      : {};
  }
  if (process.env.STOPIQ_REQUIRE_NAMESPACED_CLAIMS === "true") return {};
  return ["transport_admin", "driver", "parent"].includes(String(raw.role))
    ? raw
    : {};
}
export function withTransportClaims(
  raw: Record<string, unknown>,
  scope: Record<string, unknown>,
) {
  return { ...raw, transport: scope };
}
export function withoutTransportClaims(raw: Record<string, unknown> = {}) {
  const next = { ...raw };
  // A host ERP may itself call a role "driver" or "parent". Once namespaced,
  // preserve every host field and leave an empty transport tombstone to prevent
  // compatibility fallback from granting access through the host's role.
  if (Object.prototype.hasOwnProperty.call(raw, "transport")) {
    next.transport = {};
    return next;
  }
  if (["transport_admin", "driver", "parent"].includes(String(next.role))) {
    for (const k of ["role", "tenantId", "branchId", "guardianOf"])
      delete next[k];
  }
  return next;
}
