import { Firestore } from "firebase-admin/firestore";
/** Attestation is enforced outside emulators; staging observation must be explicit. */
export const callableOptions = {
  enforceAppCheck:
    process.env.FUNCTIONS_EMULATOR !== "true" &&
    process.env.STOPIQ_APP_CHECK_ENFORCE !== "false",
};
export function liveSendingAllowed(
  config: Record<string, unknown> | undefined,
  now = Date.now(),
  env = process.env,
) {
  return (
    !env.FIRESTORE_EMULATOR_HOST &&
    env.NOTIFICATIONS_DRY_RUN === "false" &&
    config?.notificationMode === "live" &&
    typeof config.liveUntil === "number" &&
    config.liveUntil > now &&
    config.liveUntil <= now + 86400000
  );
}
export async function tenantLiveSending(db: Firestore, tenantId: string) {
  return liveSendingAllowed(
    (await db.doc(`tenants/${tenantId}/config/release`).get()).data(),
  );
}
