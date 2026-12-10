import { z } from "zod";
import type { ErpGateway, ErpScope, StudentPage } from "./types";
import {
  studentSchema,
  branchSchema,
  classSchema,
  erpScopeSchema,
} from "./types";
import type { ErpOperationsGateway, TransportLink } from "../operations/erp";
import { id } from "../transport";

export const guardianSchema = z.object({ studentId: id, firebaseUid: id });
export const identitySchema = erpScopeSchema
  .extend({
    subject: z.string().uuid(),
    firebaseUid: id,
    active: z.boolean(),
    role: z.enum(["transport_admin", "driver", "parent"]),
    revision: z.number().int().nonnegative().safe(),
    guardianLinks: z.array(guardianSchema).max(20),
  })
  .strict();
export type IdentityState = z.infer<typeof identitySchema>;
const updatedAt = z.string().datetime();
const wireStudent = studentSchema.extend({ updatedAt });
const wireBranch = branchSchema.extend({ updatedAt });
const link = z
  .object({
    studentId: id,
    routeId: id,
    pickupStopId: id,
    dropStopId: id,
    academicYearId: id,
    status: z.enum(["active", "inactive"]),
  })
  .strict();
export class ErpHttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
  ) {
    super(`ERP HTTP ${status}: ${code}`);
  }
}
export type HttpOptions = {
  baseUrl: string;
  credentialId: string;
  serviceCredential: string;
  scopes: ErpScope[];
  timeoutMs?: number;
  attempts?: number;
  fetcher?: typeof fetch;
  sleep?: (ms: number) => Promise<void>;
};
/** No redirects, ambient credentials, DB access or fixture fallback. */
export class HttpErpGateway implements ErpGateway, ErpOperationsGateway {
  private readonly base: URL;
  private readonly revisions = new Map<string, number>();
  constructor(readonly options: HttpOptions) {
    this.base = new URL(options.baseUrl);
    if (
      this.base.username ||
      this.base.password ||
      this.base.search ||
      this.base.hash ||
      (this.base.protocol !== "https:" &&
        !(
          this.base.protocol === "http:" &&
          ["127.0.0.1", "localhost", "[::1]"].includes(this.base.hostname)
        ))
    )
      throw Error("ERP origin must be HTTPS or loopback HTTP");
    if (
      this.base.pathname !== "/" ||
      !/^[A-Za-z0-9_-]{1,64}$/.test(options.credentialId) ||
      options.serviceCredential.length < 32 ||
      /[\r\n]/.test(options.serviceCredential)
    )
      throw Error("Invalid ERP service configuration");
    options.scopes.forEach((s) => erpScopeSchema.parse(s));
    if (
      !options.scopes.length ||
      (options.attempts ?? 3) < 1 ||
      (options.attempts ?? 3) > 4 ||
      (options.timeoutMs ?? 3000) < 1 ||
      (options.timeoutMs ?? 3000) > 10000
    )
      throw Error("Invalid ERP bounds");
  }
  private key(s: ErpScope) {
    return `${s.tenantId}/${s.branchId}`;
  }
  private path(s: ErpScope) {
    erpScopeSchema.parse(s);
    if (!this.options.scopes.some((a) => this.key(a) === this.key(s)))
      throw new ErpHttpError(403, "scope_denied");
    return `/api/integrations/stopiq/v1/tenants/${s.tenantId}/branches/${s.branchId}`;
  }
  private scope(s: ErpScope, data: ErpScope) {
    if (this.key(s) !== this.key(data))
      throw new ErpHttpError(502, "scope_mismatch");
  }
  private revision(s: ErpScope, revision: number) {
    if (
      this.revisions.has(this.key(s)) &&
      this.revisions.get(this.key(s)) !== revision
    )
      throw new ErpHttpError(409, "snapshot_changed");
  }
  async request(
    path: string,
    body?: unknown,
    commandId?: string,
  ): Promise<unknown> {
    const attempts = this.options.attempts ?? 3;
    for (let attempt = 0; attempt < attempts; attempt++) {
      try {
        const response = await (this.options.fetcher ?? fetch)(
          new URL(path, this.base),
          {
            method: body === undefined ? "GET" : "POST",
            redirect: "error",
            signal: AbortSignal.timeout(this.options.timeoutMs ?? 3000),
            headers: {
              Authorization: `Bearer ${this.options.serviceCredential}`,
              "X-StopIQ-Key-Id": this.options.credentialId,
              "Content-Type": "application/json",
              ...(commandId ? { "Idempotency-Key": id.parse(commandId) } : {}),
            },
            ...(body === undefined ? {} : { body: JSON.stringify(body) }),
          },
        );
        if (!response.ok) {
          let code = response.status === 409 ? "conflict" : "request_failed";
          // Preserve only the two public phone-grant denials, never arbitrary
          // upstream text. Bound even an error body before parsing it.
          if (response.status === 403 && response.body) {
            const reader = response.body.getReader(),
              chunks: Uint8Array[] = [];
            let size = 0;
            try {
              while (true) {
                const item = await reader.read();
                if (item.done) break;
                size += item.value.length;
                if (size > 8192) break;
                chunks.push(item.value);
              }
              if (size <= 8192) {
                const parsed = JSON.parse(Buffer.concat(chunks).toString());
                if (
                  ["driver_not_registered", "identity_revoked"].includes(
                    parsed.error?.code,
                  )
                )
                  code = parsed.error.code;
              }
            } catch {
              /* Keep generic service denial. */
            } finally {
              await reader.cancel();
            }
          }
          throw new ErpHttpError(response.status, code);
        }
        if (!response.headers.get("content-type")?.includes("application/json"))
          throw new ErpHttpError(502, "invalid_content_type");
        if (Number(response.headers.get("content-length")) > 2_000_000)
          throw new ErpHttpError(502, "response_too_large");
        const text = await response.text();
        if (Buffer.byteLength(text) > 2_000_000)
          throw new ErpHttpError(502, "response_too_large");
        return JSON.parse(text);
      } catch (e) {
        const retry =
          e instanceof ErpHttpError
            ? [429, 502, 503, 504].includes(e.status) &&
              e.code === "request_failed"
            : e instanceof TypeError ||
              (e instanceof Error &&
                ["TimeoutError", "AbortError"].includes(e.name));
        if (!retry || attempt + 1 === attempts)
          throw e instanceof ErpHttpError
            ? e
            : new ErpHttpError(503, "unavailable");
        await (
          this.options.sleep ?? ((ms) => new Promise((r) => setTimeout(r, ms)))
        )(Math.min(1000, 100 * 2 ** attempt) + Math.floor(Math.random() * 50));
      }
    }
    throw new ErpHttpError(503, "unavailable");
  }
  async getBranch(s: ErpScope) {
    const result = wireBranch.parse(
      await this.request(`${this.path(s)}/branch`),
    );
    this.scope(s, result);
    this.revisions.set(this.key(s), result.revision);
    return result;
  }
  async getStudentsByBranch(
    s: ErpScope,
    cursor?: string,
  ): Promise<StudentPage> {
    const path = this.path(s);
    if (!this.revisions.has(this.key(s))) await this.getBranch(s);
    const result = erpScopeSchema
      .extend({
        revision: z.number().int().nonnegative().safe(),
        students: z.array(wireStudent).max(100),
        nextCursor: id.nullable(),
      })
      .parse(
        await this.request(
          `${path}/students?limit=100${cursor ? `&after=${id.parse(cursor)}` : ""}&revision=${this.revisions.get(this.key(s))}`,
        ),
      );
    this.scope(s, result);
    this.revision(s, result.revision);
    let previous = cursor;
    for (const student of result.students) {
      this.scope(s, student);
      if (previous && student.studentId <= previous)
        throw new ErpHttpError(502, "pagination_invalid");
      previous = student.studentId;
    }
    if (
      result.nextCursor !== null &&
      (!result.students.length || result.nextCursor !== previous)
    )
      throw new ErpHttpError(502, "pagination_invalid");
    return { students: result.students, nextCursor: result.nextCursor };
  }
  async getGuardiansForStudent(s: ErpScope, studentId: string) {
    const result = erpScopeSchema
      .extend({
        studentId: id,
        revision: z.number().int().nonnegative().safe(),
        guardians: z
          .array(z.object({ subject: z.string().uuid(), firebaseUid: id }))
          .max(20),
      })
      .parse(
        await this.request(
          `${this.path(s)}/students/${id.parse(studentId)}/guardians`,
        ),
      );
    this.scope(s, result);
    this.revision(s, result.revision);
    if (
      result.studentId !== studentId ||
      result.guardians.some((g) => g.firebaseUid !== `vn_${g.subject}`)
    )
      throw new ErpHttpError(502, "identity_mismatch");
    const uids = result.guardians.map((g) => g.firebaseUid);
    if (new Set(uids).size !== uids.length)
      throw new ErpHttpError(502, "duplicate_guardian");
    return uids;
  }
  async getClassList(s: ErpScope) {
    const result = erpScopeSchema
      .extend({
        revision: z.number().int().nonnegative().safe(),
        classes: z.array(classSchema).max(2000),
      })
      .parse(await this.request(`${this.path(s)}/classes`));
    this.scope(s, result);
    this.revision(s, result.revision);
    result.classes.forEach((c) => this.scope(s, c));
    if (
      new Set(result.classes.map((c) => c.classId)).size !==
      result.classes.length
    )
      throw new ErpHttpError(502, "duplicate_class");
    return result.classes;
  }
  async assignment(s: ErpScope, studentId: string, academicYearId: string) {
    const result = erpScopeSchema
      .extend({
        revision: z.number().int().nonnegative().safe(),
        assignment: link.nullable(),
      })
      .parse(
        await this.request(
          `${this.path(s)}/students/${id.parse(studentId)}/transport?academicYearId=${id.parse(academicYearId)}`,
        ),
      );
    this.scope(s, result);
    if (
      result.assignment &&
      (result.assignment.studentId !== studentId ||
        result.assignment.academicYearId !== academicYearId)
    )
      throw new ErpHttpError(502, "assignment_mismatch");
    return result;
  }
  async assign(s: ErpScope, links: TransportLink[], commandId: string) {
    const parsed = z.array(link).min(1).max(100).parse(links);
    if (new Set(parsed.map((l) => l.studentId)).size !== parsed.length)
      throw Error("Duplicate assignment");
    const result = erpScopeSchema
      .extend({
        commandId: id,
        revision: z.number().int().nonnegative().safe(),
      })
      .parse(
        await this.request(
          `${this.path(s)}/transport-assignments`,
          { links: parsed },
          commandId,
        ),
      );
    this.scope(s, result);
    if (result.commandId !== commandId)
      throw new ErpHttpError(502, "command_mismatch");
    this.revisions.delete(this.key(s));
  }
  async staff(s: ErpScope, cursor?: string) {
    const result = erpScopeSchema
      .extend({
        items: z
          .array(
            z.object({
              staffId: id,
              uid: id,
              displayName: z.string(),
              phone: z.string(),
            }),
          )
          .max(50),
        nextCursor: id.nullable(),
      })
      .parse(
        await this.request(
          `${this.path(s)}/staff?limit=50${cursor ? `&after=${id.parse(cursor)}` : ""}`,
        ),
      );
    this.scope(s, result);
    let previous = cursor;
    for (const item of result.items) {
      if (previous && item.staffId <= previous)
        throw new ErpHttpError(502, "pagination_invalid");
      previous = item.staffId;
    }
    if (
      result.nextCursor !== null &&
      (!result.items.length || result.nextCursor !== previous)
    )
      throw new ErpHttpError(502, "pagination_invalid");
    return { items: result.items, nextCursor: result.nextCursor };
  }
  async driverOption(s: ErpScope, phone: string) {
    const result = z
      .object({
        tenantId: id,
        branchId: id,
        scopeKey: z.string().regex(/^[a-f0-9]{64}$/),
        displayName: z.string().min(1).max(256),
        schoolName: z.string().min(1).max(256),
        branchName: z.string().min(1).max(256),
        roles: z.array(z.literal("driver")).length(1),
      })
      .strict()
      .parse(
        await this.request(`${this.path(s)}/identity/driver-option`, { phone }),
      );
    this.scope(s, result);
    return result;
  }
  async driverAssertion(s: ErpScope, phone: string): Promise<string> {
    z.string()
      .regex(/^\+[1-9][0-9]{7,14}$/)
      .parse(phone);
    return z
      .object({ assertion: z.string().max(16000) })
      .strict()
      .parse(
        await this.request(`${this.path(s)}/identity/driver-assertions`, {
          phone,
        }),
      ).assertion;
  }
  async identity(s: ErpScope, subject: string): Promise<IdentityState> {
    const state = identitySchema.parse(
      await this.request(
        `${this.path(s)}/identities/${z.string().uuid().parse(subject)}`,
      ),
    );
    this.scope(s, state);
    if (
      state.subject !== subject ||
      state.firebaseUid !== `vn_${subject}` ||
      state.guardianLinks.some((g) => g.firebaseUid !== state.firebaseUid)
    )
      throw new ErpHttpError(502, "identity_mismatch");
    return state;
  }
}
export function httpGatewayFromEnvironment(): HttpErpGateway {
  return new HttpErpGateway({
    baseUrl: process.env.STOPIQ_ERP_HTTP_URL ?? "",
    credentialId: process.env.STOPIQ_ERP_KEY_ID ?? "",
    serviceCredential: process.env.STOPIQ_ERP_SERVICE_CREDENTIAL ?? "",
    scopes: JSON.parse(process.env.STOPIQ_ERP_SCOPES ?? "[]"),
  });
}
