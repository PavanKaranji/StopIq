import { z } from "zod";
import { id } from "../transport";
export const erpScopeSchema = z.object({ tenantId: id, branchId: id }).strict();
export type ErpScope = z.infer<typeof erpScopeSchema>;
export const studentSchema = erpScopeSchema.extend({
  studentId: id,
  displayName: z.string().min(1),
  classId: id,
  photoUrl: z.string().nullable(),
  revision: z.number().int().nonnegative().safe(),
  updatedAt: z.string().datetime().optional(),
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
  revision: z.number().int().nonnegative().safe(),
  updatedAt: z.string().datetime().optional(),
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
