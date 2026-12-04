import { Firestore } from "firebase-admin/firestore";
import { getDataConnect } from "firebase-admin/data-connect";
import { z } from "zod";
import { id } from "../transport";

export const erpScopeSchema = z.object({ tenantId: id, branchId: id }).strict();
export type ErpScope = z.infer<typeof erpScopeSchema>;
export const studentSchema = erpScopeSchema.extend({
  studentId: id,
  displayName: z.string().min(1),
  classId: id,
  photoUrl: z.string().nullable(),
  revision: z.number().int().nonnegative(),
  active: z.boolean(),
  transport: z
    .object({
      routeId: id,
      pickupStopId: id,
      dropStopId: id,
      academicYearId: id,
      status: z.enum(["active", "inactive"]),
    })
    .nullable(),
});
export type ErpStudent = z.infer<typeof studentSchema>;
export const branchSchema = erpScopeSchema.extend({
  name: z.string(),
  academicYearId: id,
  revision: z.number().int().nonnegative(),
});
export const classSchema = erpScopeSchema.extend({
  classId: id,
  name: z.string(),
});
export type ErpBranch = z.infer<typeof branchSchema>;
export type ErpClass = z.infer<typeof classSchema>;
export interface StudentPage {
  students: ErpStudent[];
  nextCursor: string | null;
}
export interface ErpGateway {
  getStudentsByBranch(scope: ErpScope, cursor?: string): Promise<StudentPage>;
  getGuardiansForStudent(scope: ErpScope, studentId: string): Promise<string[]>;
  getBranch(scope: ErpScope): Promise<ErpBranch>;
  getClassList(scope: ErpScope): Promise<ErpClass[]>;
}
export function fixturePath(scope: ErpScope) {
  erpScopeSchema.parse(scope);
  return `_erpFixtures/${scope.tenantId}_${scope.branchId}`;
}
export function requireEmulator() {
  if (
    !/^(localhost|127\.0\.0\.1):\d+$/.test(
      process.env.FIRESTORE_EMULATOR_HOST ?? "",
    ) ||
    process.env.GCLOUD_PROJECT !== "demo-stopiq"
  )
    throw Error(
      "ERP fixtures are restricted to demo-stopiq loopback emulators",
    );
}
/** Synthetic source only; never selected in production. Clients have no access. */
export class EmulatorErpGateway implements ErpGateway {
  constructor(readonly db: Firestore) {
    requireEmulator();
  }
  async getStudentsByBranch(
    scope: ErpScope,
    cursor?: string,
  ): Promise<StudentPage> {
    let query = this.db
      .doc(fixturePath(scope))
      .collection("students")
      .orderBy("studentId")
      .limit(100);
    if (cursor) query = query.startAfter(id.parse(cursor));
    const docs = (await query.get()).docs;
    return {
      students: docs.map((d) => studentSchema.parse(d.data())),
      nextCursor: docs.length === 100 ? docs[docs.length - 1].id : null,
    };
  }
  async getGuardiansForStudent(scope: ErpScope, studentId: string) {
    const data = (
      await this.db
        .doc(`${fixturePath(scope)}/guardians/${id.parse(studentId)}`)
        .get()
    ).data();
    if (!data) throw Error("Missing guardian source record");
    return z.array(z.string().min(1).max(128)).parse(data.guardianUids);
  }
  async getBranch(scope: ErpScope) {
    return branchSchema.parse(
      (await this.db.doc(fixturePath(scope)).get()).data(),
    );
  }
  async getClassList(scope: ErpScope) {
    return (
      await this.db.doc(fixturePath(scope)).collection("classes").get()
    ).docs.map((d) => classSchema.parse(d.data()));
  }
}
export interface ErpQueryExecutor {
  execute(name: string, variables: Record<string, unknown>): Promise<unknown>;
}
/** Integration seam: host must merge the connector templates and match aliases/shapes. */
export class DataConnectErpGateway implements ErpGateway {
  constructor(readonly executor?: ErpQueryExecutor) {}
  private async query(name: string, variables: Record<string, unknown>) {
    if (!this.executor)
      throw Error(`VidyaNexus connector not configured: ${name}`);
    return this.executor.execute(name, variables);
  }
  async getStudentsByBranch(
    scope: ErpScope,
    cursor?: string,
  ): Promise<StudentPage> {
    const branch = await this.getBranch(scope);
    const result = z
      .object({
        students: z.array(studentSchema.omit({ transport: true })),
        studentTransports: z.array(
          z.object({
            studentId: id,
            routeId: id,
            pickupStopId: id,
            dropStopId: id,
            academicYearId: id,
            status: z.enum(["active", "inactive"]),
          }),
        ),
      })
      .parse(
        await this.query("StopIQGetStudentsByBranch", {
          ...erpScopeSchema.parse(scope),
          academicYearId: branch.academicYearId,
          afterStudentId: cursor ?? "",
          limit: 100,
        }),
      );
    const students = result.students.map((student) =>
      studentSchema.parse({
        ...student,
        transport:
          result.studentTransports.find(
            (link) => link.studentId === student.studentId,
          ) ?? null,
      }),
    );
    return {
      students,
      nextCursor:
        students.length === 100
          ? students[students.length - 1].studentId
          : null,
    };
  }
  async getGuardiansForStudent(scope: ErpScope, studentId: string) {
    const result = z
      .object({
        guardians: z.array(z.object({ uid: z.string().min(1).max(128) })),
      })
      .parse(
        await this.query("StopIQGetGuardiansForStudent", {
          ...erpScopeSchema.parse(scope),
          studentId: id.parse(studentId),
        }),
      );
    return result.guardians.map((g) => g.uid);
  }
  async getBranch(scope: ErpScope) {
    return z
      .object({ branch: branchSchema })
      .parse(await this.query("StopIQGetBranch", erpScopeSchema.parse(scope)))
      .branch;
  }
  async getClassList(scope: ErpScope) {
    return z
      .object({ classes: z.array(classSchema) })
      .parse(
        await this.query("StopIQGetClassList", erpScopeSchema.parse(scope)),
      ).classes;
  }
}
export function createErpGateway(db: Firestore): ErpGateway {
  if (process.env.FIRESTORE_EMULATOR_HOST) return new EmulatorErpGateway(db);
  // No fallback to fixture/master data outside the emulator.
  if (process.env.STOPIQ_ERP_CONNECTOR_READY !== "true")
    return new DataConnectErpGateway();
  const serviceId = process.env.STOPIQ_ERP_SERVICE,
    location = process.env.STOPIQ_ERP_LOCATION,
    connectorId = process.env.STOPIQ_ERP_CONNECTOR;
  if (!serviceId || !location || !connectorId)
    return new DataConnectErpGateway();
  const connector = getDataConnect({
    serviceId,
    location,
    connector: connectorId,
  });
  return new DataConnectErpGateway({
    async execute(name, variables) {
      // Service-account execution is privileged; only this allowlisted read API is exposed.
      const result = await connector.executeQuery(name, variables);
      return result.data;
    },
  });
}
