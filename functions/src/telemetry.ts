import { logger } from "firebase-functions";
import { Database } from "firebase-admin/database";
import { Firestore } from "firebase-admin/firestore";
import { getHaversineDistance, calculateClockTime } from "./eta_helper";
export interface Point {
  lat: number;
  lng: number;
  speed: number;
  capturedAt: number;
  seq: number;
}
interface Stop {
  stopId: string;
  name: string;
  lat: number;
  lng: number;
  sequence: number;
}
const distance = (
  a: { lat: number; lng: number },
  b: { lat: number; lng: number },
) => getHaversineDistance(a.lat, a.lng, b.lat, b.lng);
/** Project onto each segment, measuring cumulative Haversine metres along the route. */
export function progress(
  point: { lat: number; lng: number },
  line: { lat: number; lng: number }[],
) {
  let along = 0,
    best = Infinity,
    result = 0;
  for (let i = 1; i < line.length; i++) {
    const a = line[i - 1],
      b = line[i],
      c = Math.cos((point.lat * Math.PI) / 180);
    const x = (b.lng - a.lng) * c,
      y = b.lat - a.lat;
    const t = Math.max(
      0,
      Math.min(
        1,
        ((point.lng - a.lng) * c * x + (point.lat - a.lat) * y) /
          (x * x + y * y || 1),
      ),
    );
    const projected = { lat: a.lat + t * y, lng: a.lng + t * (b.lng - a.lng) },
      d = distance(point, projected),
      length = distance(a, b);
    if (d < best) {
      best = d;
      result = along + t * length;
    }
    along += length;
  }
  return { along: result, offset: Number.isFinite(best) ? best : 0 };
}
export function estimate(
  point: Point,
  stops: Stop[],
  line: { lat: number; lng: number }[],
  speed: number,
  now: number,
) {
  const here = progress(point, line),
    velocity = Math.max(2, Math.min(30, speed || 20 / 3.6));
  return Object.fromEntries(
    stops
      .sort((a, b) => a.sequence - b.sequence)
      .map((stop, index) => {
        const there = progress(stop, line),
          meters =
            line.length < 2
              ? distance(point, stop)
              : here.offset +
                Math.max(0, there.along - here.along) +
                there.offset;
        const seconds = Math.round(meters / velocity + index * 20),
          minutes = Math.ceil(seconds / 60);
        return [
          stop.stopId,
          {
            stopId: stop.stopId,
            stopName: stop.name,
            distanceRemainingMeters: Math.round(meters),
            etaSeconds: seconds,
            etaMinutes: minutes,
            etaTime: calculateClockTime(minutes, new Date(now)),
            positionTs: point.capturedAt,
            updatedAt: now,
          },
        ];
      }),
  );
}
export interface Metrics {
  distanceMeters: number;
  stationarySeconds: number;
  smoothedSpeed: number;
  seq: number;
  lastPoint: Point | null;
}
export function accumulate(points: Point[], initial?: Metrics): Metrics {
  const result: Metrics = initial
    ? { ...initial }
    : {
        distanceMeters: 0,
        stationarySeconds: 0,
        smoothedSpeed: 20 / 3.6,
        seq: 0,
        lastPoint: null,
      };
  for (const p of [...points].sort((a, b) => a.seq - b.seq)) {
    if (p.seq <= result.seq) continue;
    const prior = result.lastPoint,
      seconds = prior ? (p.capturedAt - prior.capturedAt) / 1000 : 0;
    if (prior && seconds > 0) {
      const d = distance(prior, p);
      if (d / seconds <= 60) result.distanceMeters += d;
      if (prior.speed < 1.5 && p.speed < 1.5)
        result.stationarySeconds += Math.min(seconds, 60);
    }
    result.smoothedSpeed = 0.25 * p.speed + 0.75 * result.smoothedSpeed;
    result.seq = p.seq;
    result.lastPoint = p;
  }
  return result;
}
export class TelemetryService {
  constructor(
    readonly db: Firestore,
    readonly rt: Database,
  ) {}
  async update(tenantId: string, tripId: string) {
    const started = Date.now();
    const root = this.rt.ref(`liveTrips/${tenantId}/${tripId}`),
      access = (await root.child("access").get()).val();
    if (access?.status !== "active" || access.expiresAt <= Date.now()) return;
    const trip = (
      await this.db
        .doc(`tenants/${tenantId}/branches/${access.branchId}/trips/${tripId}`)
        .get()
    ).data();
    if (trip?.status !== "in_progress") return;
    const old = (await root.child("metrics").get()).val() as Metrics | null;
    const pending =
      (
        await root
          .child("points")
          .orderByChild("seq")
          .startAt((old?.seq ?? 0) + 1)
          .get()
      ).val() ?? {};
    const points = Object.values(pending) as Point[];
    if (!points.length) return;
    const result = await root
      .child("metrics")
      .transaction((current) => accumulate(points, current ?? undefined));
    const metrics = result.snapshot.val() as Metrics,
      p = metrics.lastPoint,
      now = Date.now();
    // Old offline samples contribute to history, never to a fresh ETA.
    if (!p || now - p.capturedAt > 60000) return;
    const remaining = trip.stops.filter(
      (s: Stop) => !trip.stopStates?.[s.stopId],
    );
    if (p.seq % 20 === 0)
      logger.info("telemetry_processed", {
        tenantId,
        tripId,
        branchId: access.branchId,
        points: points.length,
        durationMs: Date.now() - started,
      });
    const estimates = estimate(
      p,
      remaining,
      trip.polyline ?? [],
      metrics.smoothedSpeed,
      now,
    );
    await root.child("eta").transaction((current) => {
      if (
        current &&
        (current.positionSeq >= p.seq || now - current.updatedAt < 10000)
      )
        return;
      return {
        positionSeq: p.seq,
        positionTs: p.capturedAt,
        updatedAt: now,
        stops: estimates,
      };
    });
  }
}
