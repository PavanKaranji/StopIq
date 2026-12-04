import { httpGatewayFromEnvironment } from "../erp/http";
import { Firestore } from "firebase-admin/firestore";
import { getDataConnect } from "firebase-admin/data-connect";
import { z } from "zod";
import {
  ErpScope,
  createErpGateway,
  DataConnectErpGateway,
  fixturePath,
  requireEmulator,
} from "../erp/gateway";
import { id } from "../transport";
export const linkSchema = z.object({
  studentId: id,
  routeId: id,
  pickupStopId: id,
  dropStopId: id,
  academicYearId: id,
  status: z.enum(["active", "inactive"]),
});
export type TransportLink = z.infer<typeof linkSchema>;
export interface Staff {
  staffId: string;
  uid: string;
  displayName: string;
  phone: string;
}
export interface ErpOperationsGateway {
  staff(
    scope: ErpScope,
    cursor?: string,
  ): Promise<{ items: Staff[]; nextCursor: string | null }>;
  assign(
    scope: ErpScope,
    links: TransportLink[],
    commandId: string,
  ): Promise<void>;
}
export class EmulatorErpOperations implements ErpOperationsGateway {
  constructor(readonly db: Firestore) {
    requireEmulator();
  }
  async staff(scope: ErpScope, cursor = "") {
    const docs = (
      await this.db
        .collection(`${fixturePath(scope)}/staff`)
        .orderBy("staffId")
        .startAfter(cursor)
        .limit(50)
        .get()
    ).docs;
    return {
      items: docs.map((d) => d.data() as Staff),
      nextCursor: docs.length === 50 ? docs[docs.length - 1].id : null,
    };
  }
  async assign(scope: ErpScope, links: TransportLink[], commandId: string) {
    const fixture = this.db.doc(fixturePath(scope));
    await this.db.runTransaction(async (tx) => {
      const command = fixture.collection("transportCommands").doc(commandId);
      if ((await tx.get(command)).exists) return;
      const rows = await Promise.all(
        links.map((l) =>
          tx.get(fixture.collection("students").doc(l.studentId)),
        ),
      );
      if (rows.some((r) => !r.exists)) throw Error("ERP student missing");
      for (let i = 0; i < links.length; i++) {
        const { studentId, ...transport } = linkSchema.parse(links[i]);
        void studentId;
        tx.update(rows[i].ref, {
          transport,
          revision: (rows[i].data()!.revision ?? 0) + 1,
        });
      }
      tx.create(command, { at: Date.now() });
    });
  }
}
/** @deprecated Archived Data Connect implementation, never selected by the runtime factory. */
export class DataConnectErpOperations implements ErpOperationsGateway {
  private connector() {
    if (process.env.STOPIQ_ERP_OPERATIONS_READY !== "true")
      throw Error("VidyaNexus M5 operations connector is not configured");
    return getDataConnect({
      serviceId: process.env.STOPIQ_ERP_SERVICE!,
      location: process.env.STOPIQ_ERP_LOCATION!,
      connector: process.env.STOPIQ_ERP_CONNECTOR!,
    });
  }
  async staff(scope: ErpScope, cursor = "") {
    const response = await this.connector().executeQuery("StopIQGetStaff", {
      ...scope,
      afterStaffId: cursor,
      limit: 50,
    });
    const result = z
      .object({
        items: z.array(
          z.object({
            staffId: id,
            uid: id,
            displayName: z.string(),
            phone: z.string(),
          }),
        ),
      })
      .parse(response.data);
    return {
      ...result,
      nextCursor:
        result.items.length === 50
          ? result.items[result.items.length - 1].staffId
          : null,
    };
  }
  async assign(scope: ErpScope, links: TransportLink[], commandId: string) {
    // Stable composite keys make replay idempotent; the transport command ledger serializes callers.
    void commandId;
    const gateway = new DataConnectErpGateway({
      execute: async (name, variables) =>
        (await this.connector().executeQuery(name, variables)).data,
    });
    const branch = await gateway.getBranch(scope),
      unresolved = new Set(links.map((l) => l.studentId));
    let cursor: string | undefined;
    do {
      const page = await gateway.getStudentsByBranch(scope, cursor);
      for (const student of page.students) {
        if (
          student.tenantId !== scope.tenantId ||
          student.branchId !== scope.branchId
        )
          throw Error("ERP scope mismatch");
        if (student.active) unresolved.delete(student.studentId);
      }
      cursor = page.nextCursor ?? undefined;
    } while (cursor && unresolved.size);
    if (
      unresolved.size ||
      links.some((l) => l.academicYearId !== branch.academicYearId)
    )
      throw Error("Active ERP student/current-year relationship required");
    await this.connector().executeMutation(
      "StopIQAssignStudentTransportBatch",
      {
        links: links.map((l) => ({ ...scope, ...linkSchema.parse(l) })),
      },
    );
  }
}
export const operationsGateway = (db: Firestore): ErpOperationsGateway =>
  process.env.FIRESTORE_EMULATOR_HOST && !process.env.STOPIQ_ERP_HTTP_URL
    ? new EmulatorErpOperations(db)
    : httpGatewayFromEnvironment();
export { createErpGateway };
