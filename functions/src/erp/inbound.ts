import type { Firestore } from "firebase-admin/firestore";
import { randomUUID } from "node:crypto";
import {
  outboxSchema,
  fingerprint,
  SignedError,
  SigningKey,
  verifyEnvelope,
} from "./signed";
import type { ErpScope } from "./gateway";
export class OutboxReceiver {
  constructor(
    readonly db: Firestore,
    readonly keys: SigningKey[],
    readonly audience: string,
    readonly reconcile: (scope: ErpScope, eventId: string) => Promise<unknown>,
    readonly identityChanged: (
      scope: ErpScope,
      subject: string,
    ) => Promise<unknown>,
  ) {}
  async receive(token: string) {
    const event = outboxSchema.parse(
      verifyEnvelope(token, "outbox", this.keys, this.audience),
    );
    if (event.entity === "identity" && !event.subject)
      throw new SignedError("subject_required", 422);
    const scope = { tenantId: event.tenantId, branchId: event.branchId };
    const registered = (
      await this.db
        .doc(`erpSyncScopes/${scope.tenantId}_${scope.branchId}`)
        .get()
    ).data();
    if (
      registered?.enabled !== true ||
      registered.tenantId !== scope.tenantId ||
      registered.branchId !== scope.branchId
    )
      throw new SignedError("scope_unregistered", 403);
    const semantic = {
      ...scope,
      eventId: event.eventId,
      entity: event.entity,
      revision: event.revision,
      occurredAt: event.occurredAt,
      studentId: event.studentId ?? null,
      subject: event.subject ?? null,
    };
    const hash = fingerprint(JSON.stringify(semantic)),
      key = fingerprint(`${event.iss}:${event.eventId}`),
      ref = this.db.doc(`erpOutboxReceipts/${key}`),
      nonce = this.db.doc(
        `erpOutboxNonces/${fingerprint(`${event.iss}:${event.jti}`)}`,
      ),
      owner = randomUUID();
    const duplicate = await this.db.runTransaction(async (tx) => {
      const [receipt, n] = await Promise.all([tx.get(ref), tx.get(nonce)]);
      if (
        (receipt.exists && receipt.data()?.hash !== hash) ||
        (n.exists && n.data()?.hash !== hash)
      )
        throw new SignedError("event_conflict", 409);
      if (receipt.data()?.status === "done") {
        tx.set(nonce, { hash, expiresAt: event.exp * 1000 });
        return true;
      }
      if (receipt.data()?.leaseUntil > Date.now())
        throw new SignedError("event_busy", 503);
      tx.set(nonce, { hash, expiresAt: event.exp * 1000 });
      tx.set(ref, {
        ...semantic,
        hash,
        owner,
        status: "processing",
        leaseUntil: Date.now() + 600000,
        attempts: (receipt.data()?.attempts ?? 0) + 1,
      });
      return false;
    });
    if (duplicate) return { eventId: event.eventId, status: "duplicate" };
    try {
      if (event.entity === "identity")
        await this.identityChanged(scope, event.subject!);
      else await this.reconcile(scope, event.eventId);
      await this.db.runTransaction(async (tx) => {
        if ((await tx.get(ref)).data()?.owner !== owner)
          throw new SignedError("lease_lost", 503);
        tx.update(ref, {
          status: "done",
          leaseUntil: 0,
          completedAt: Date.now(),
        });
        tx.delete(this.db.doc(`erpInboundDeadLetters/${key}`));
      });
      return { eventId: event.eventId, status: "processed" };
    } catch {
      await this.db.runTransaction(async (tx) => {
        if ((await tx.get(ref)).data()?.owner !== owner) return;
        tx.update(ref, { status: "failed", leaseUntil: 0 });
        tx.set(this.db.doc(`erpInboundDeadLetters/${key}`), {
          ...semantic,
          status: "retryable",
          reason: "handler_failed",
          failedAt: Date.now(),
        });
      });
      throw new SignedError("handler_failed", 503);
    }
  }
}
