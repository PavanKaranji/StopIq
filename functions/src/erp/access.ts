import { onRequest } from "firebase-functions/v2/https";
import type { Auth } from "firebase-admin/auth";
import { getAuth } from "firebase-admin/auth";
import type { Firestore } from "firebase-admin/firestore";
import { z } from "zod";
import { erpScopeSchema } from "./gateway";
import { localIntegrationRuntime } from "./endpoints";
import {
  SignedError,
  assertionSchema,
  verifyEnvelope,
  fingerprint,
} from "./signed";
import type { IdentityBridge } from "./bridge";
import { ErpHttpError, type HttpErpGateway } from "./http";

/** A Firebase phone session is proof of phone control, never proof of a tenant or role. */
export async function exchangeDriverPhone(
  auth: Auth,
  gateway: Pick<HttpErpGateway, "driverAssertion">,
  bridge: IdentityBridge,
  token: string,
  scope: z.infer<typeof erpScopeSchema>,
) {
  let verified;
  try {
    verified = await auth.verifyIdToken(token, true);
  } catch {
    throw new SignedError("invalid_phone_session");
  }
  if (
    verified.firebase?.sign_in_provider !== "phone" ||
    !/^\+[1-9][0-9]{7,14}$/.test(verified.phone_number ?? "")
  )
    throw new SignedError("phone_auth_required", 403);
  const user = await auth.getUser(verified.uid);
  if (user.disabled || user.phoneNumber !== verified.phone_number)
    throw new SignedError("phone_session_revoked", 403);
  let assertion: string;
  try {
    assertion = await gateway.driverAssertion(scope, verified.phone_number!);
  } catch (error) {
    // The ERP rejects an absent/revoked phone grant before issuing an assertion.
    // Preserve that denial for the client; credential failures/outages stay retryable.
    if (error instanceof ErpHttpError && error.status === 403)
      throw new SignedError("driver_access_denied", 403);
    throw error;
  }
  const data = assertionSchema.parse(
    verifyEnvelope(assertion, "identity", bridge.keys, bridge.audience),
  );
  if (data.identity.role !== "driver")
    throw new SignedError("driver_required", 403);
  const result = await bridge.exchange(assertion, scope);
  await bridge.db
    .doc(`erpPhoneSessions/${result.uid}`)
    .set({ phoneUid: verified.uid, updatedAt: Date.now() });
  return result;
}
export async function discoverDriverScopes(
  auth: Auth,
  gateway: Pick<HttpErpGateway, "options" | "driverOption">,
  token: string,
) {
  let session;
  try {
    session = await auth.verifyIdToken(token, true);
  } catch {
    throw new SignedError("invalid_phone_session");
  }
  if (
    session.firebase?.sign_in_provider !== "phone" ||
    !/^\+[1-9][0-9]{7,14}$/.test(session.phone_number ?? "")
  )
    throw new SignedError("phone_auth_required", 403);
  const user = await auth.getUser(session.uid);
  if (user.disabled || user.phoneNumber !== session.phone_number)
    throw new SignedError("phone_session_revoked", 403);
  if (gateway.options.scopes.length > 100)
    throw new SignedError("scope_limit_exceeded", 503);
  const choices = [];
  let revoked = false;
  for (const s of gateway.options.scopes) {
    try {
      choices.push(await gateway.driverOption(s, session.phone_number!));
    } catch (e) {
      if (
        e instanceof ErpHttpError &&
        e.status === 403 &&
        e.code === "identity_revoked"
      ) {
        revoked = true;
        continue;
      }
      if (!(
        e instanceof ErpHttpError &&
        e.status === 403 &&
        e.code === "driver_not_registered"
      ))
        throw e;
    }
  }
  if (!choices.length)
    throw new SignedError(
      revoked ? "identity_revoked" : "no_transport_access",
      403,
    );
  return { identityKey: fingerprint(session.phone_number!), choices };
}
async function rate(db: Firestore, uid: string) {
  const ref = db.doc(`erpAccessRates/${fingerprint(uid)}`),
    minute = Math.floor(Date.now() / 60000);
  await db.runTransaction(async (tx) => {
    const old = (await tx.get(ref)).data();
    const count = old?.minute === minute ? Number(old.count) + 1 : 1;
    if (count > 30) throw new SignedError("rate_limited", 429);
    tx.set(ref, { minute, count });
  });
}
export function accessHandler(
  kind: "phone" | "logout",
  runtime = localIntegrationRuntime,
) {
  return async (
    req: { method: string; body: unknown; headers: Record<string, unknown> },
    res: {
      status: (s: number) => { json: (v: unknown) => unknown };
      setHeader: (k: string, v: string) => unknown;
    },
  ) => {
    res.setHeader("Cache-Control", "no-store");
    if (process.env.STOPIQ_ACCESS_ENABLED !== "true") {
      res.status(404).json({ error: { code: "not_found", retryable: false } });
      return;
    }
    if (req.method !== "POST") {
      res
        .status(405)
        .json({ error: { code: "method_not_allowed", retryable: false } });
      return;
    }
    try {
      const token = /^Bearer ([^\s]{1,8192})$/.exec(
        String(req.headers.authorization ?? ""),
      )?.[1];
      if (!token) throw new SignedError("invalid_session");
      const { bridge, gateway } = runtime(),
        auth = getAuth();
      let session;
      try {
        session = await auth.verifyIdToken(token, true);
      } catch {
        throw new SignedError("invalid_session");
      }
      await rate(bridge.db, session.uid);
      if (kind === "phone") {
        const input = z
          .object({
            scopeKey: z
              .string()
              .regex(/^[a-f0-9]{64}$/)
              .optional(),
          })
          .strict()
          .parse(req.body);
        const { identityKey, choices } = await discoverDriverScopes(
          auth,
          gateway,
          token,
        );
        if (!input.scopeKey) {
          res.status(200).json({
            identityKey,
            scopes: choices.map((c) => ({
              scopeKey: c.scopeKey,
              displayName: c.displayName,
              schoolName: c.schoolName,
              branchName: c.branchName,
              roles: c.roles,
            })),
          });
        } else {
          const choice = choices.find((c) => c.scopeKey === input.scopeKey);
          if (!choice) throw new SignedError("scope_not_available", 403);
          res.status(200).json(
            await exchangeDriverPhone(auth, gateway, bridge, token, {
              tenantId: choice.tenantId,
              branchId: choice.branchId,
            }),
          );
        }
      } else {
        z.object({}).strict().parse(req.body);
        const record = await bridge.db
          .doc(`erpBridgeIdentities/${session.uid}`)
          .get();
        if (!record.exists || record.data()?.firebaseUid !== session.uid)
          throw new SignedError("transport_session_required", 403);
        // A logout never needs the ERP online and cannot revoke another uid.
        const state = record.data()!;
        const phone = (
          await bridge.db.doc(`erpPhoneSessions/${session.uid}`).get()
        ).data();
        if (phone?.phoneUid)
          await auth.revokeRefreshTokens(String(phone.phoneUid));
        await bridge.invalidate(
          state as Parameters<IdentityBridge["invalidate"]>[0],
        );
        res.status(200).json({ revoked: true });
      }
    } catch (e) {
      const status =
        e instanceof SignedError
          ? e.status
          : e instanceof z.ZodError
            ? 422
            : 503;
      res.status(status).json({
        error: {
          code:
            e instanceof SignedError
              ? e.code
              : status === 422
                ? "invalid_request"
                : "dependency_unavailable",
          retryable: status === 503 || status === 429,
        },
      });
    }
  };
}
export const stopiqExchangeDriverPhone = onRequest(
  { cors: false, timeoutSeconds: 60 },
  accessHandler("phone"),
);
export const stopiqRevokeTransportSession = onRequest(
  { cors: false, timeoutSeconds: 60 },
  accessHandler("logout"),
);
