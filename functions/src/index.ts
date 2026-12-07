import { setGlobalOptions } from "firebase-functions/v2/options";
import { activeScope } from "./operations/common";
import { callableOptions } from "./readiness/controls";
import { TelemetryService } from "./telemetry";
import { initializeApp, getApps } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { transportRealtime } from "./realtime";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { onValueWritten } from "firebase-functions/v2/database";
import { ZodError } from "zod";
import {
  TransportService,
  startSchema,
  endSchema,
  attendanceSchema,
} from "./transport";

setGlobalOptions({ maxInstances: 20, concurrency: 40 });
if (!getApps().length) initializeApp();
const db = getFirestore("transport");
const service = new TransportService(db, transportRealtime());
async function safe<T>(action: () => Promise<T>): Promise<T> {
  try {
    return await action();
  } catch (e) {
    if (e instanceof ZodError)
      throw new HttpsError("invalid-argument", "Invalid transport input.");
    throw e;
  }
}
export const setRoleAndSchool = onCall(callableOptions, () => {
  throw new HttpsError(
    "permission-denied",
    "VidyaNexus owns identity and custom claims. Client role provisioning is disabled.",
  );
});
export const startTrip = onCall(callableOptions, (req) =>
  safe(async () =>
    service.start(
      await activeScope(req.auth, "driver"),
      startSchema.parse(req.data),
    ),
  ),
);
export const endTrip = onCall(callableOptions, (req) =>
  safe(async () =>
    service.end(
      await activeScope(req.auth, "driver"),
      endSchema.parse(req.data).tripId,
    ),
  ),
);
export const markAttendance = onCall(callableOptions, (req) =>
  safe(async () =>
    service.attendance(
      await activeScope(req.auth, "driver"),
      attendanceSchema.parse(req.data),
    ),
  ),
);
export const reviewRouteSubmission = onCall(callableOptions, (req) =>
  safe(async () =>
    service.review(await activeScope(req.auth, "transport_admin"), req.data),
  ),
);
export const resolveStopOverride = onCall(callableOptions, (req) =>
  safe(async () =>
    service.resolveOverride(
      await activeScope(req.auth, "transport_admin"),
      req.data,
    ),
  ),
);
export const advanceStop = onCall(callableOptions, (req) =>
  safe(async () =>
    service.advanceStop(await activeScope(req.auth, "driver"), req.data),
  ),
);
export const onBusLocationUpdate = onValueWritten(
  "/liveTrips/{tenantId}/{tripId}/position",
  async (event) =>
    new TelemetryService(db, transportRealtime()).update(
      event.params.tenantId,
      event.params.tripId,
    ),
);
// B1 ERP ingress is the signed HTTP receiver; do not deploy the legacy unsigned topic ingress.
export { reconcileErpNightly } from "./erp/triggers";

export * from "./notifications/triggers";

export * from "./operations/triggers";

export { transportSystemHealth } from "./readiness/health";

export {
  stopiqReceiveErpOutbox,
  stopiqExchangeErpIdentity,
} from "./erp/endpoints";

export {
  stopiqExchangeDriverPhone,
  stopiqRevokeTransportSession,
} from "./erp/access";

export { transportEmergencyRevoke } from "./erp/emergency";
