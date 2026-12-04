import { createHash } from "node:crypto";
export const eventTypes = [
  "trip_started",
  "bus_approaching",
  "bus_arrived",
  "student_boarded",
  "student_dropped",
  "trip_delayed",
  "route_changed",
  "trip_ended",
  "driver_stale",
  "sos_alert",
  "admin_broadcast",
  "document_expiring",
] as const;
export type EventType = (typeof eventTypes)[number];
export const safety = (type: EventType) =>
  ["sos_alert", "driver_stale"].includes(type);
export const digest = (value: unknown) =>
  createHash("sha256").update(JSON.stringify(value)).digest("hex");
export function eventKey(
  tenantId: string,
  branchId: string,
  tripId: string,
  stopId: string,
  type: EventType,
  discriminator = "",
) {
  return digest([tenantId, branchId, tripId, stopId, type, discriminator]);
}
export interface DomainEvent {
  key: string;
  tenantId: string;
  branchId: string;
  tripId: string;
  routeId: string;
  busId: string;
  stopId: string;
  stopName: string;
  type: EventType;
  studentIds: string[];
  eta: number;
  message: string;
  createdAt: number;
  adminOnly: boolean;
}
export interface Preferences {
  language?: "en" | "kn";
  events?: Partial<Record<EventType, boolean>>;
  mutedChildren?: string[];
  quiet?: { enabled: boolean; start: string; end: string; timeZone: string };
}
export function inQuietHours(p: Preferences, now: number) {
  if (!p.quiet?.enabled || p.quiet.start === p.quiet.end) return false;
  const clock = new Intl.DateTimeFormat("en-GB", {
    timeZone: p.quiet.timeZone,
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).format(new Date(now));
  const { start, end } = p.quiet;
  return start < end
    ? clock >= start && clock < end
    : clock >= start || clock < end;
}
export interface Student {
  studentId: string;
  displayName?: string;
  name?: string;
  guardianUids: string[];
  stopId?: string;
}
export function recipients(
  event: DomainEvent,
  students: Student[],
  preferences: Record<string, Preferences>,
  now: number,
) {
  const result = new Map<string, Student[]>();
  for (const student of students) {
    if (
      event.studentIds.length &&
      !event.studentIds.includes(student.studentId)
    )
      continue;
    for (const uid of new Set(student.guardianUids)) {
      const p = preferences[uid] ?? {};
      if (
        !safety(event.type) &&
        (p.events?.[event.type] === false ||
          p.mutedChildren?.includes(student.studentId) ||
          inQuietHours(p, now))
      )
        continue;
      const group = result.get(uid) ?? [];
      if (!group.some((s) => s.studentId === student.studentId))
        group.push(student);
      result.set(uid, group);
    }
  }
  return result;
}
const templates: Record<"en" | "kn", Record<EventType, string>> = {
  en: {
    trip_started: "{bus}: trip started for {students}.",
    bus_approaching:
      "{bus} is approaching {stop} for {students}. ETA {eta} min.",
    bus_arrived: "{bus} has arrived at {stop} for {students}.",
    student_boarded: "{students} boarded {bus} at {stop}.",
    student_dropped: "{students} got off {bus} at {stop}.",
    trip_delayed: "{bus} is behind schedule for {students}. {message}",
    route_changed:
      "Route changed for {students} on {bus}. Check the updated stops.",
    trip_ended: "{bus}: trip ended for {students}.",
    driver_stale: "GPS updates stopped for {bus}. Contact the driver.",
    sos_alert: "SOS on {bus}: {message}",
    admin_broadcast: "{message}",
    document_expiring: "{bus}: document expires in {eta} days. {message}",
  },
  kn: {
    trip_started: "{students} ಅವರಿಗಾಗಿ {bus} ಪ್ರಯಾಣ ಪ್ರಾರಂಭವಾಗಿದೆ.",
    bus_approaching:
      "{students} ಅವರಿಗಾಗಿ {bus}, {stop} ಸಮೀಪಿಸುತ್ತಿದೆ. ಅಂದಾಜು {eta} ನಿಮಿಷ.",
    bus_arrived: "{students} ಅವರಿಗಾಗಿ {bus}, {stop} ತಲುಪಿದೆ.",
    student_boarded: "{students}, {stop} ನಲ್ಲಿ {bus} ಹತ್ತಿದ್ದಾರೆ.",
    student_dropped: "{students}, {stop} ನಲ್ಲಿ {bus} ಇಳಿದಿದ್ದಾರೆ.",
    trip_delayed: "{students} ಅವರ {bus} ನಿಗದಿತ ಸಮಯಕ್ಕಿಂತ ತಡವಾಗಿದೆ. {message}",
    route_changed: "{students} ಅವರ {bus} ಮಾರ್ಗ ಬದಲಾಗಿದೆ. ಹೊಸ ನಿಲ್ದಾಣಗಳನ್ನು ಪರಿಶೀಲಿಸಿ.",
    trip_ended: "{students} ಅವರ {bus} ಪ್ರಯಾಣ ಮುಗಿದಿದೆ.",
    driver_stale: "{bus} ಜಿಪಿಎಸ್ ಮಾಹಿತಿ ನಿಂತಿದೆ. ಚಾಲಕರನ್ನು ಸಂಪರ್ಕಿಸಿ.",
    sos_alert: "{bus} ನಲ್ಲಿ ತುರ್ತು ಸಹಾಯ: {message}",
    admin_broadcast: "{message}",
    document_expiring: "{bus}: ದಾಖಲೆ {eta} ದಿನಗಳಲ್ಲಿ ಮುಕ್ತಾಯಗೊಳ್ಳುತ್ತದೆ. {message}",
  },
};
export function render(
  type: EventType,
  language: "en" | "kn",
  values: Record<string, string | number>,
) {
  return {
    title: type === "sos_alert" ? "StopIQ SOS" : "StopIQ",
    body: templates[language][type].replace(/\{(\w+)\}/g, (_, key: string) =>
      String(values[key] ?? ""),
    ),
  };
}
export interface Thresholds {
  approachMinutes: number;
  approachRadius: number;
  arrivalRadius: number;
  exitMargin: number;
  delayMinutes: number;
  staleMinutes: number;
  timeZone: string;
}
export const defaults: Thresholds = {
  approachMinutes: 5,
  approachRadius: 500,
  arrivalRadius: 60,
  exitMargin: 50,
  delayMinutes: 10,
  staleMinutes: 3,
  timeZone: "Asia/Kolkata",
};
export interface DetectionState {
  approaching?: boolean;
  arrived?: boolean;
  candidate?: number;
}
/** Two qualifying samples, Schmitt exit band, then a permanent per-trip latch. */
export function detectStop(
  old: DetectionState,
  meters: number,
  etaMinutes: number,
  c: Thresholds,
): { state: DetectionState; events: EventType[] } {
  const state = { ...old },
    events: EventType[] = [];
  if (!state.approaching) {
    if (meters <= c.approachRadius || etaMinutes <= c.approachMinutes)
      state.candidate = (state.candidate ?? 0) + 1;
    else if (
      meters > c.approachRadius + c.exitMargin &&
      etaMinutes > c.approachMinutes + 1
    )
      state.candidate = 0;
    if ((state.candidate ?? 0) >= 2 || meters <= c.arrivalRadius) {
      state.approaching = true;
      events.push("bus_approaching");
    }
  }
  if (!state.arrived && meters <= c.arrivalRadius) {
    state.arrived = true;
    events.push("bus_arrived");
  }
  return { state, events };
}
export function scheduledDelay(
  startedAt: string,
  scheduledTime: string,
  etaSeconds: number,
  now: number,
  timeZone: string,
) {
  // Local calendar date is frozen to the trip start; preserve overnight stop rollover.
  const parts = (n: number) =>
    Object.fromEntries(
      new Intl.DateTimeFormat("en-CA", {
        timeZone,
        year: "numeric",
        month: "2-digit",
        day: "2-digit",
        hour: "2-digit",
        minute: "2-digit",
        hourCycle: "h23",
      })
        .formatToParts(n)
        .map((p) => [p.type, p.value]),
    );
  const start = parts(Date.parse(startedAt)),
    current = parts(now);
  const day = (p: Record<string, string>) =>
    Date.UTC(+p.year, +p.month - 1, +p.day) / 86400000;
  const [h, m] = scheduledTime.split(":").map(Number);
  let scheduled = h * 60 + m;
  if (scheduled < +start.hour * 60 + +start.minute - 720) scheduled += 1440;
  return (
    (day(current) - day(start)) * 1440 +
    +current.hour * 60 +
    +current.minute +
    etaSeconds / 60 -
    scheduled
  );
}
