import { randomUUID, sign, generateKeyPairSync } from "node:crypto";
import type { Firestore } from "firebase-admin/firestore";
import type { Database } from "firebase-admin/database";
import type { Auth } from "firebase-admin/auth";
import { HttpsError } from "firebase-functions/v2/https";
import { transportClaims } from "../claims";
import {
  assertionSchema,
  fingerprint,
  SignedError,
  SigningKey,
  verifyEnvelope,
} from "./signed";
import { IdentityState, identitySchema } from "./http";
import type { ErpScope } from "./gateway";

const canonical = (s: IdentityState) =>
  JSON.stringify({
    ...s,
    guardianLinks: [...s.guardianLinks].sort((a, b) =>
      a.studentId.localeCompare(b.studentId),
    ),
  });
export type TokenSigner = {
  account: string;
  sign: (data: Buffer) => Promise<Buffer>;
};
/** Explicit signer seam. B1 only binds an ephemeral emulator signer, never ADC or IAM. */
export function emulatorTokenSigner(): TokenSigner {
  if (
    process.env.GCLOUD_PROJECT !== "demo-stopiq" ||
    !/^127\.0\.0\.1:\d+$/.test(process.env.FIREBASE_AUTH_EMULATOR_HOST ?? "")
  )
    throw Error("Bridge signer is not configured outside demo emulator");
  const { privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
  return {
    account: "bridge@demo-stopiq.iam.gserviceaccount.com",
    sign: async (data) => sign("RSA-SHA256", data, privateKey),
  };
}
export async function mintShortCustomToken(
  signer: TokenSigner,
  uid: string,
  claims: Record<string, unknown>,
  now: number,
) {
  const encode = (v: unknown) =>
    Buffer.from(JSON.stringify(v)).toString("base64url");
  const input = `${encode({ alg: "RS256", typ: "JWT" })}.${encode({
    iss: signer.account,
    sub: signer.account,
    aud: "https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit",
    iat: now,
    exp: now + 300,
    uid,
    claims,
  })}`;
  return `${input}.${(await signer.sign(Buffer.from(input))).toString("base64url")}`;
}
export async function assertBridgeAccess(
  db: Firestore,
  auth: { uid: string; token: Record<string, unknown> },
) {
  if ((await db.doc(`transportEmergencyRevocations/${auth.uid}`).get()).exists)
    throw new HttpsError(
      "permission-denied",
      "Transport access emergency-revoked.",
    );
  const doc = await db.doc(`bridgeAccess/${auth.uid}`).get();
  if (!auth.uid.startsWith("vn_") && !doc.exists) return;
  const c = transportClaims(auth.token),
    a = doc.data();
  if (
    !a?.active ||
    a.grantId !== c.grantId ||
    a.tenantId !== c.tenantId ||
    a.branchId !== c.branchId ||
    a.role !== c.role ||
    a.expiresAt <= Date.now() ||
    Number(c.expiresAt) <= Date.now() ||
    !Number.isFinite(c.expiresAt)
  )
    throw new HttpsError(
      "permission-denied",
      "Bridge grant expired or revoked.",
    );
}
export class IdentityBridge {
  constructor(
    readonly db: Firestore,
    readonly rt: Database,
    readonly auth: Auth,
    readonly keys: SigningKey[],
    readonly audience: string,
    readonly current: (
      scope: ErpScope,
      subject: string,
    ) => Promise<IdentityState>,
    readonly reconcile: (scope: ErpScope, eventId: string) => Promise<unknown>,
    readonly signer: TokenSigner,
  ) {}
  async invalidate(state: IdentityState) {
    const ref = this.db.doc(`bridgeAccess/${state.firebaseUid}`);
    const accepted = await this.db.runTransaction(async (tx) => {
      const old = (await tx.get(ref)).data();
      if (old && old.revision > state.revision) return false;
      tx.set(ref, {
        ...state,
        active: false,
        grantId: "revoked",
        expiresAt: 0,
        updatedAt: Date.now(),
      });
      tx.set(this.db.doc(`erpBridgeIdentities/${state.firebaseUid}`), state);
      return true;
    });
    if (!accepted) return;
    await this.rt
      .ref(`bridgeAccess/${state.firebaseUid}`)
      .set({ active: false, revision: state.revision });
    try {
      await this.auth.setCustomUserClaims(state.firebaseUid, { transport: {} });
      await this.auth.revokeRefreshTokens(state.firebaseUid);
    } catch (e) {
      if ((e as { code?: string }).code !== "auth/user-not-found") throw e;
    }
  }
  async exchange(token: string, expected: ErpScope) {
    const now = Math.floor(Date.now() / 1000);
    const assertion = assertionSchema.parse(
      verifyEnvelope(token, "identity", this.keys, this.audience, now),
    );
    const claimed = assertion.identity;
    if (
      assertion.tenantId !== expected.tenantId ||
      assertion.branchId !== expected.branchId ||
      claimed.tenantId !== assertion.tenantId ||
      claimed.branchId !== assertion.branchId ||
      claimed.firebaseUid !== `vn_${claimed.subject}` ||
      claimed.guardianLinks.some((g) => g.firebaseUid !== claimed.firebaseUid)
    )
      throw new SignedError("scope_mismatch", 403);
    const current = identitySchema.parse(
      await this.current(expected, claimed.subject),
    );
    if (
      current.firebaseUid !== claimed.firebaseUid ||
      current.subject !== claimed.subject ||
      current.tenantId !== expected.tenantId ||
      current.branchId !== expected.branchId
    )
      throw new SignedError("scope_mismatch", 403);
    if (!current.active || canonical(current) !== canonical(claimed)) {
      await this.invalidate(current);
      throw new SignedError("identity_changed_or_revoked", 403);
    }
    // Consume assertion and serialize this identity; crashes consume the assertion, requiring a new ERP assertion.
    const nonce = this.db.doc(
        `erpAssertionNonces/${fingerprint(`${assertion.iss}:${assertion.jti}`)}`,
      ),
      lock = this.db.doc(`erpIdentityLocks/${current.firebaseUid}`),
      owner = randomUUID();
    const reusableGrant = await this.db.runTransaction(async (tx) => {
      const [n, l, a, emergency] = await Promise.all([
        tx.get(nonce),
        tx.get(lock),
        tx.get(this.db.doc(`bridgeAccess/${current.firebaseUid}`)),
        tx.get(
          this.db.doc(`transportEmergencyRevocations/${current.firebaseUid}`),
        ),
      ]);
      if (emergency.exists) throw new SignedError("emergency_revoked", 403);
      if (n.exists) throw new SignedError("assertion_replayed", 409);
      if (l.data()?.expiresAt > Date.now())
        throw new SignedError("identity_busy", 409);
      if ((a.data()?.revision ?? -1) > current.revision)
        throw new SignedError("stale_identity", 409);
      tx.create(nonce, {
        usedAt: Date.now(),
        expiresAt: assertion.exp * 1000,
        subject: current.subject,
      });
      tx.set(lock, { owner, expiresAt: Date.now() + 600000 });
      const previous = a.data();
      return previous?.active &&
        previous.identityHash === fingerprint(canonical(current)) &&
        previous.expiresAt > Date.now()
        ? String(previous.grantId)
        : null;
    });
    try {
      if (!reusableGrant) await this.invalidate(current);
      const registered = await this.db
        .doc(`erpSyncScopes/${current.tenantId}_${current.branchId}`)
        .get();
      if (
        registered.data()?.enabled !== true ||
        registered.data()?.tenantId !== current.tenantId ||
        registered.data()?.branchId !== current.branchId
      )
        throw new SignedError("scope_unregistered", 403);
      const marker =
        current.role === "driver" ? "driverAccess" : "guardianAccess";
      if (
        current.role !== "transport_admin" &&
        (await this.db.doc(`${marker}/${current.firebaseUid}`).get()).data()
          ?.active === false
      )
        throw new SignedError("access_revoked", 403);
      if (current.role === "parent")
        await this.reconcile(expected, `identity:${assertion.jti}`);
      const latest = await this.current(expected, claimed.subject);
      if (canonical(latest) !== canonical(current))
        throw new SignedError("identity_changed", 409);
      try {
        const user = await this.auth.getUser(current.firebaseUid);
        if (user.disabled) throw new SignedError("user_disabled", 403);
      } catch (e) {
        if ((e as { code?: string }).code === "auth/user-not-found")
          await this.auth.createUser({ uid: current.firebaseUid });
        else throw e;
      }
      const grantId = reusableGrant ?? randomUUID(),
        expiresAt = (Math.floor(Date.now() / 1000) + 300) * 1000;
      const claims = {
        transport: {
          tenantId: current.tenantId,
          branchId: current.branchId,
          role: current.role,
          guardianOf: current.guardianLinks.map((g) => g.studentId),
          identityRevision: current.revision,
          grantId,
          expiresAt,
        },
      };
      if (Buffer.byteLength(JSON.stringify(claims)) > 1000)
        throw new SignedError("claims_too_large", 422);
      // Keep claims token-bound: Auth refresh cannot silently upgrade an old session into a new scope.
      await this.auth.setCustomUserClaims(current.firebaseUid, {
        transport: {},
      });
      const access = {
        ...current,
        active: true,
        grantId,
        expiresAt,
        identityHash: fingerprint(canonical(current)),
      };
      await this.rt.ref(`bridgeAccess/${current.firebaseUid}`).set(access);
      await this.db.runTransaction(async (tx) => {
        const ref = this.db.doc(`bridgeAccess/${current.firebaseUid}`),
          record = (await tx.get(ref)).data();
        const lease = (await tx.get(lock)).data();
        if (
          (
            await tx.get(
              this.db.doc(
                `transportEmergencyRevocations/${current.firebaseUid}`,
              ),
            )
          ).exists
        )
          throw new SignedError("emergency_revoked", 403);
        if (
          lease?.owner !== owner ||
          lease.expiresAt < Date.now() ||
          record?.revision !== current.revision ||
          record?.grantId !== (reusableGrant ?? "revoked")
        )
          throw new SignedError("identity_changed", 409);
        tx.set(ref, access);
      });
      const customToken = await mintShortCustomToken(
        this.signer,
        current.firebaseUid,
        claims,
        Math.floor(Date.now() / 1000),
      );
      return {
        customToken,
        expiresIn: 300,
        grantExpiresAt: expiresAt,
        uid: current.firebaseUid,
      };
    } catch (e) {
      await this.invalidate(current).catch(() => undefined);
      throw e;
    } finally {
      await this.db.runTransaction(async (tx) => {
        if ((await tx.get(lock)).data()?.owner === owner) tx.delete(lock);
      });
    }
  }
}
