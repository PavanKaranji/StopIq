import { onRequest } from "firebase-functions/v2/https";
import { getFirestore } from "firebase-admin/firestore";
import { getAuth } from "firebase-admin/auth";
import { z } from "zod";
import { transportRealtime } from "../realtime";
import { httpGatewayFromEnvironment } from "./http";
import { ErpSyncService } from "./sync";
import { erpScopeSchema } from "./gateway";
import {
  SigningKey,
  SignedError,
  verifyEnvelope,
  assertionSchema,
} from "./signed";
import { IdentityBridge, emulatorTokenSigner } from "./bridge";
import { OutboxReceiver } from "./inbound";
/** B1 runtime deliberately refuses cloud execution; later signer/IAM binding requires review. */
export function localIntegrationRuntime() {
  for (const name of [
    "FIRESTORE_EMULATOR_HOST",
    "FIREBASE_AUTH_EMULATOR_HOST",
    "FIREBASE_DATABASE_EMULATOR_HOST",
  ])
    if (!/^127\.0\.0\.1:\d+$/.test(process.env[name] ?? ""))
      throw new SignedError("local_runtime_required", 503);
  if (process.env.GCLOUD_PROJECT !== "demo-stopiq")
    throw new SignedError("local_runtime_required", 503);
  const gateway = httpGatewayFromEnvironment();
  if (
    !["127.0.0.1", "localhost", "[::1]"].includes(
      new URL(gateway.options.baseUrl).hostname,
    )
  )
    throw new SignedError("local_erp_required", 503);
  const keys = JSON.parse(
    process.env.STOPIQ_ERP_PUBLIC_KEYS ?? "[]",
  ) as SigningKey[];
  if (!keys.length) throw new SignedError("signing_keys_unconfigured", 503);
  const db = getFirestore("transport"),
    rt = transportRealtime(),
    sync = new ErpSyncService(db, rt, gateway);
  const reconcile = (scope: z.infer<typeof erpScopeSchema>, id: string) =>
    sync.reconcile(scope, id);
  const bridge = new IdentityBridge(
    db,
    rt,
    getAuth(),
    keys,
    "stopiq:demo-stopiq",
    (s, u) => gateway.identity(s, u),
    reconcile,
    emulatorTokenSigner(),
  );
  return {
    bridge,
    gateway,
    receiver: new OutboxReceiver(
      db,
      keys,
      "stopiq:demo-stopiq",
      reconcile,
      async (s, u) => {
        await bridge.invalidate(await gateway.identity(s, u));
        await reconcile(s, `identity:${u}`);
      },
    ),
  };
}
export async function exchangeDerivedAssertion(
  bridge: IdentityBridge,
  assertion: string,
) {
  const signed = assertionSchema.parse(
    verifyEnvelope(assertion, "identity", bridge.keys, bridge.audience),
  );
  return bridge.exchange(assertion, {
    tenantId: signed.tenantId,
    branchId: signed.branchId,
  });
}
export function integrationHandler(
  kind: "outbox" | "identity",
  runtime = localIntegrationRuntime,
) {
  return async (
    req: { method: string; body: unknown },
    res: {
      status: (s: number) => { json: (v: unknown) => unknown };
      setHeader: (k: string, v: string) => unknown;
    },
  ) => {
    res.setHeader("Cache-Control", "no-store");
    if (req.method !== "POST") {
      res
        .status(405)
        .json({ error: { code: "method_not_allowed", retryable: false } });
      return;
    }
    try {
      const schema =
        kind === "outbox"
          ? z.object({ signedEvent: z.string().max(16000) }).strict()
          : z.object({ assertion: z.string().max(16000) }).strict();
      const data = schema.parse(req.body);
      const services = runtime();
      const result =
        "signedEvent" in data
          ? await services.receiver.receive(data.signedEvent)
          : await exchangeDerivedAssertion(services.bridge, data.assertion);
      res.status(200).json(result);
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
          retryable: status === 503,
        },
      });
    }
  };
}
export const stopiqReceiveErpOutbox = onRequest(
  { timeoutSeconds: 540, cors: false },
  integrationHandler("outbox"),
);
export const stopiqExchangeErpIdentity = onRequest(
  { timeoutSeconds: 540, cors: false },
  integrationHandler("identity"),
);
