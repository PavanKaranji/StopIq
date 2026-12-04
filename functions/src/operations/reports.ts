import { Firestore, DocumentData } from "firebase-admin/firestore";
import { Database } from "firebase-admin/database";
import { getStorage } from "firebase-admin/storage";
import { createHmac, timingSafeEqual } from "node:crypto";
import { resolve as resolvePath } from "node:path";
import PDFDocument from "pdfkit";
import { z } from "zod";
import { Scope, branchPath, id } from "../transport";
import { assertAdmin, pages, day } from "./common";
import { reportLabel, localizeRows } from "./report_labels";
import { scheduledDelay } from "../notifications/domain";
export const reportKinds = [
  "attendance",
  "student_history",
  "punctuality",
  "distance_duration",
  "utilisation",
  "late_departure",
  "notifications",
] as const;
export interface TripFact {
  tripId: string;
  date: string;
  routeId: string;
  driverId: string;
  busId: string;
  distanceMeters: number;
  durationSeconds: number;
  lateDepartureMinutes: number | null;
  stops: DocumentData[];
  attendance: DocumentData[];
  notifications: { accepted: number; failed: number; events: number };
}
export function aggregate(facts: TripFact[]) {
  const utilisation: Record<
    string,
    { trips: number; distanceMeters: number; durationSeconds: number }
  > = {};
  for (const f of facts)
    for (const key of [`driver:${f.driverId}`, `vehicle:${f.busId}`]) {
      const value = (utilisation[key] ??= {
        trips: 0,
        distanceMeters: 0,
        durationSeconds: 0,
      });
      value.trips++;
      value.distanceMeters += f.distanceMeters;
      value.durationSeconds += f.durationSeconds;
    }
  return {
    trips: facts.length,
    distanceMeters: facts.reduce((n, f) => n + f.distanceMeters, 0),
    durationSeconds: facts.reduce((n, f) => n + f.durationSeconds, 0),
    boarded: facts.reduce(
      (n, f) => n + f.attendance.filter((a) => a.boardedAt).length,
      0,
    ),
    dropped: facts.reduce(
      (n, f) => n + f.attendance.filter((a) => a.deboardedAt).length,
      0,
    ),
    lateDepartures: facts.filter((f) => (f.lateDepartureMinutes ?? 0) > 0)
      .length,
    notificationsAccepted: facts.reduce(
      (n, f) => n + f.notifications.accepted,
      0,
    ),
    notificationsFailed: facts.reduce((n, f) => n + f.notifications.failed, 0),
    utilisation,
  };
}
export function reportRows(
  kind: (typeof reportKinds)[number],
  facts: TripFact[],
  studentId?: string,
): Record<string, unknown>[] {
  if (kind === "utilisation")
    return Object.entries(aggregate(facts).utilisation).map(
      ([resource, values]) => ({ resource, ...values }),
    );
  return facts.flatMap((f) => {
    const base = {
      date: f.date,
      tripId: f.tripId,
      routeId: f.routeId,
      driverId: f.driverId,
      busId: f.busId,
    };
    switch (kind) {
      case "attendance":
      case "student_history":
        return f.attendance
          .filter((a) => !studentId || a.studentId === studentId)
          .map((a) => ({ ...base, ...a }));
      case "punctuality":
        return f.stops.map((s) => ({ ...base, ...s }));
      case "late_departure":
        return [{ ...base, lateDepartureMinutes: f.lateDepartureMinutes }];
      case "notifications":
        return [{ ...base, ...f.notifications }];
      default:
        return [
          {
            ...base,
            distanceMeters: f.distanceMeters,
            durationSeconds: f.durationSeconds,
          },
        ];
    }
  });
}
export function csv(rows: Record<string, unknown>[]) {
  const keys = [...new Set(rows.flatMap((r) => Object.keys(r)))];
  const escape = (v: unknown) => {
    let s =
      typeof v === "object" && v !== null ? JSON.stringify(v) : String(v ?? "");
    if (/^[=+@\-\t\r]/.test(s)) s = "'" + s;
    return '"' + s.replace(/"/g, '""') + '"';
  };
  return (
    "\ufeff" +
    [
      keys.map(escape).join(","),
      ...rows.map((r) => keys.map((k) => escape(r[k])).join(",")),
    ].join("\r\n")
  );
}
export async function pdf(rows: Record<string, unknown>[], title: string) {
  return new Promise<Buffer>((resolve, reject) => {
    const doc = new PDFDocument({ margin: 36, size: "A4" }),
      chunks: Buffer[] = [];
    doc.on("data", (c) => chunks.push(c));
    doc.on("end", () => resolve(Buffer.concat(chunks)));
    doc.on("error", reject);
    doc.font(
      process.env.STOPIQ_REPORT_FONT ||
        resolvePath(__dirname, "../../assets/NotoSansKannada.ttf"),
    );
    doc.fontSize(16).text(title);
    doc.moveDown();
    doc.fontSize(9);
    for (const row of rows) {
      doc.text(
        Object.entries(row)
          .map(
            ([k, v]) =>
              `${k}: ${v === null ? "—" : typeof v === "object" ? JSON.stringify(v) : v}`,
          )
          .join("  |  "),
      );
      doc.moveDown(0.5);
    }
    doc.end();
  });
}
const emulatorKey = "stopiq-local-emulator-report-signature-only";
export function emulatorSignature(path: string, expires: number) {
  return createHmac("sha256", emulatorKey)
    .update(`${path}\n${expires}`)
    .digest("hex");
}
export function validEmulatorSignature(
  path: string,
  expires: number,
  sig: string,
  now = Date.now(),
) {
  const expected = Buffer.from(emulatorSignature(path, expires));
  const supplied = Buffer.from(sig);
  return (
    Number.isFinite(expires) &&
    expires > now &&
    expires <= now + 900000 &&
    expected.length === supplied.length &&
    timingSafeEqual(expected, supplied)
  );
}
export async function storeExport(
  base: string,
  fileName: string,
  content: Buffer,
  type: string,
) {
  const storagePath = `${base}/reports/${fileName}`,
    bucket = getStorage().bucket(
      process.env.STOPIQ_STORAGE_BUCKET ||
        (process.env.FIREBASE_STORAGE_EMULATOR_HOST
          ? "demo-stopiq.appspot.com"
          : undefined),
    );
  await bucket.file(storagePath).save(content, {
    contentType: type,
    resumable: false,
    metadata: { cacheControl: "private, no-store" },
  });
  return signedObject(storagePath);
}
export async function signedObject(storagePath: string) {
  const bucket = getStorage().bucket(
    process.env.STOPIQ_STORAGE_BUCKET ||
      (process.env.FIREBASE_STORAGE_EMULATOR_HOST
        ? "demo-stopiq.appspot.com"
        : undefined),
  );
  const expiresAt = Date.now() + 15 * 60000;
  const downloadUrl = process.env.FIREBASE_STORAGE_EMULATOR_HOST
    ? `http://127.0.0.1:5001/demo-stopiq/us-central1/downloadEmulatorReport?path=${encodeURIComponent(storagePath)}&expires=${expiresAt}&signature=${emulatorSignature(storagePath, expiresAt)}`
    : (
        await bucket
          .file(storagePath)
          .getSignedUrl({ version: "v4", action: "read", expires: expiresAt })
      )[0];
  return { storagePath, downloadUrl, expiresAt };
}
export class ReportService {
  constructor(
    readonly db: Firestore,
    readonly rt: Database,
  ) {}
  async materialize(base: string, tripId: string) {
    const ref = this.db.doc(`${base}/trips/${tripId}`),
      trip = (await ref.get()).data();
    if (!trip || trip.status !== "completed") return;
    const config =
        (await this.db.doc(`${base}/config/operations`).get()).data() ?? {},
      timeZone = config.timeZone ?? "Asia/Kolkata";
    const attendance = (await ref.collection("attendance").get()).docs.map(
      (d) => {
        const a = d.data();
        return {
          studentId: d.id,
          name: a.studentName ?? "",
          status: a.status,
          stopId: a.stopId,
          boardedAt: a.boardedAt ?? null,
          deboardedAt: a.deboardedAt ?? null,
        };
      },
    );
    let accepted = 0,
      failed = 0,
      events = 0;
    for await (const rows of pages(
      this.db
        .collection(`${base}/notificationEvents`)
        .where("tripId", "==", tripId),
    )) {
      for (const n of rows) {
        accepted += n.data().deliveredCount ?? 0;
        failed += n.data().failedCount ?? 0;
        events++;
      }
    }
    const fact: TripFact = {
      tripId,
      date: day(trip.startedAt, timeZone),
      routeId: trip.routeId,
      driverId: trip.driverId,
      busId: trip.busId,
      distanceMeters: trip.summary?.distanceMeters ?? 0,
      durationSeconds: trip.summary?.durationSeconds ?? 0,
      lateDepartureMinutes: trip.scheduledDeparture
        ? Math.max(
            0,
            scheduledDelay(
              trip.startedAt,
              trip.scheduledDeparture,
              0,
              Date.parse(trip.startedAt),
              timeZone,
            ),
          )
        : null,
      attendance,
      stops: (trip.stops ?? []).map((stop: DocumentData) => {
        const actual = trip.stopStates?.[stop.stopId]?.at;
        return {
          stopId: stop.stopId,
          stop: stop.name,
          scheduled: stop.scheduledTime,
          actual: actual ?? null,
          state: trip.stopStates?.[stop.stopId]?.status ?? "unrecorded",
          delayMinutes: actual
            ? scheduledDelay(
                trip.startedAt,
                stop.scheduledTime,
                0,
                Date.parse(actual),
                timeZone,
              )
            : null,
        };
      }),
      notifications: { accepted, failed, events },
    };
    await this.db.doc(`${base}/reportFacts/${tripId}`).set(fact);
  }
  async daily(base: string, date: string) {
    const facts: TripFact[] = [];
    for await (const rows of pages(
      this.db.collection(`${base}/reportFacts`).where("date", "==", date),
    ))
      facts.push(...rows.map((d) => d.data() as TripFact));
    const result = aggregate(facts);
    await this.db
      .doc(`${base}/reportDays/${date}`)
      .set({ ...result, date, computedAt: Date.now() });
    return result;
  }
  async generate(s: Scope, data: unknown) {
    assertAdmin(s);
    const input = z
      .object({
        kind: z.enum(reportKinds),
        from: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
        to: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
        branchId: id,
        studentId: id.optional(),
        routeId: id.optional(),
        driverId: id.optional(),
        format: z.enum(["csv", "pdf"]),
        language: z.enum(["en", "kn"]).default("en"),
      })
      .strict()
      .parse(data);
    if (input.branchId !== s.branchId)
      throw Error("Report branch must match authenticated branch");
    const range = Date.parse(input.to) - Date.parse(input.from);
    if (!Number.isFinite(range) || range < 0 || range > 31 * 86400000)
      throw Error("Choose at most 32 calendar days");
    const base = branchPath(s),
      facts: TripFact[] = [];
    for await (const docs of pages(
      this.db
        .collection(`${base}/reportFacts`)
        .where("date", ">=", input.from)
        .where("date", "<=", input.to)
        .orderBy("date"),
    )) {
      facts.push(
        ...docs
          .map((d) => d.data() as TripFact)
          .filter(
            (f) =>
              (!input.routeId || f.routeId === input.routeId) &&
              (!input.driverId || f.driverId === input.driverId),
          ),
      );
      if (facts.length > 5000) throw Error("Narrow report range");
    }
    const rows = localizeRows(
      reportRows(input.kind, facts, input.studentId),
      input.language,
    );
    const content =
      input.format === "csv"
        ? Buffer.from(csv(rows))
        : await pdf(
            rows,
            `${input.language === "kn" ? "ಸಾರಿಗೆ ವರದಿ" : "Transport report"}: ${reportLabel(input.kind, input.language)} ${input.from} — ${input.to}`,
          );
    const fileName = `${this.db.collection("_ids").doc().id}.${input.format}`,
      result = await storeExport(
        base,
        fileName,
        content,
        input.format === "csv" ? "text/csv; charset=utf-8" : "application/pdf",
      );
    await this.db.collection(`${base}/reportExports`).add({
      ...input,
      createdBy: s.uid,
      createdAt: Date.now(),
      rows: rows.length,
      ...result,
    });
    return { ...result, rows: rows.length };
  }
}
