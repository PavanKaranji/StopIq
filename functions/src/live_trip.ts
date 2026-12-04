import { Database } from "firebase-admin/database";
import { z } from "zod";
import { id } from "./transport";
export const positionSchema = z.object({
  tenantId: id,
  branchId: id,
  tripId: id,
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  speed: z.number().min(0).max(100),
  heading: z.number().min(0).lt(360),
  ts: z.number(),
  capturedAt: z.number().optional(),
  seq: z.number().int().positive().optional(),
  pointId: z.string().optional(),
  status: z.enum(["en_route", "traffic", "stopped"]),
  estimatedDelayMinutes: z.number().min(0).max(480).optional(),
});
export type LivePosition = z.infer<typeof positionSchema>;
/** Privileged Functions-side reader; callers must derive scope from trusted event/claims. */
export class LiveTripReader {
  constructor(readonly database: Database) {}
  async readActive(
    tenantId: string,
    tripId: string,
  ): Promise<LivePosition | null> {
    id.parse(tenantId);
    id.parse(tripId);
    const snapshot = await this.database
      .ref(`liveTrips/${tenantId}/${tripId}`)
      .get();
    const grant = snapshot.child("access").val(),
      raw = snapshot.child("position").val();
    if (
      !grant ||
      grant.status !== "active" ||
      grant.expiresAt <= Date.now() ||
      !raw
    )
      return null;
    const p = positionSchema.parse(raw);
    if (
      p.tenantId !== tenantId ||
      p.tripId !== tripId ||
      p.branchId !== grant.branchId
    )
      throw Error("Telemetry scope mismatch");
    return p;
  }
}
