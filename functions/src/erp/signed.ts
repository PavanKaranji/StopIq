import { createPublicKey, verify, createHash } from "node:crypto";
import { z } from "zod";
import { erpScopeSchema } from "./gateway";
import { identitySchema } from "./http";
import { id } from "../transport";
export const envelope = erpScopeSchema.extend({
  iss: z.literal("vidyanexus-erp"),
  aud: z.string().min(1),
  jti: id,
  iat: z.number().int(),
  exp: z.number().int(),
  kind: z.enum(["identity", "outbox"]),
});
export const assertionSchema = envelope
  .extend({ kind: z.literal("identity"), identity: identitySchema })
  .strict();
export const outboxSchema = envelope
  .extend({
    kind: z.literal("outbox"),
    eventId: id,
    entity: z.enum([
      "student",
      "guardian",
      "branch",
      "class",
      "studentTransport",
      "identity",
    ]),
    revision: z.number().int().nonnegative().safe(),
    occurredAt: z.string().datetime(),
    studentId: id.optional(),
    subject: z.string().uuid().optional(),
  })
  .strict();
export type SigningKey = {
  kid: string;
  publicKey: string;
  scopes: { tenantId: string; branchId: string }[];
  purposes: ("identity" | "outbox")[];
  notBefore: number;
  notAfter: number;
};
export class SignedError extends Error {
  constructor(
    readonly code: string,
    readonly status = 401,
  ) {
    super(code);
  }
}
export const fingerprint = (x: string) =>
  createHash("sha256").update(x).digest("hex");
/** Fixed Ed25519 algorithm, local allowlisted keyring; never trusts jku/x5u/embedded keys. */
export function verifyEnvelope(
  token: string,
  kind: "identity" | "outbox",
  keys: SigningKey[],
  audience: string,
  now = Math.floor(Date.now() / 1000),
) {
  if (typeof token !== "string" || token.length > 16000)
    throw new SignedError("invalid_signature");
  const parts = token.split(".");
  if (
    parts.length !== 3 ||
    parts.some((p) => !p || !/^[A-Za-z0-9_-]+$/.test(p))
  )
    throw new SignedError("invalid_signature");
  try {
    const header = z
      .object({ alg: z.literal("EdDSA"), typ: z.literal("JWT"), kid: id })
      .strict()
      .parse(JSON.parse(Buffer.from(parts[0], "base64url").toString()));
    const key = keys.find(
      (k) =>
        k.kid === header.kid &&
        k.purposes.includes(kind) &&
        now >= k.notBefore &&
        now < k.notAfter,
    );
    if (
      !key ||
      createPublicKey(key.publicKey).asymmetricKeyType !== "ed25519" ||
      !verify(
        null,
        Buffer.from(`${parts[0]}.${parts[1]}`),
        key.publicKey,
        Buffer.from(parts[2], "base64url"),
      )
    )
      throw Error("signature");
    const payload = JSON.parse(Buffer.from(parts[1], "base64url").toString());
    const parsed = envelope.strip().parse(payload);
    if (
      parsed.kind !== kind ||
      parsed.aud !== audience ||
      parsed.iat > now + 5 ||
      parsed.exp <= now ||
      parsed.exp <= parsed.iat ||
      parsed.exp - parsed.iat > 60 ||
      parsed.iat < now - 65
    )
      throw Error("expiry");
    if (
      !key.scopes.some(
        (s) => s.tenantId === parsed.tenantId && s.branchId === parsed.branchId,
      )
    )
      throw Error("scope");
    return payload as unknown;
  } catch {
    throw new SignedError("invalid_signature_or_scope");
  }
}
