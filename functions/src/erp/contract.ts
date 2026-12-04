import {
  ErpGateway,
  ErpScope,
  studentSchema,
  branchSchema,
  classSchema,
} from "./gateway";
import { strict as assert } from "node:assert";
/** Shared, read-only conformance suite: any ErpGateway implementation can run it. */
export async function verifyErpContract(
  gateway: ErpGateway,
  scope: ErpScope,
  expected?: { studentIds: string[]; guardianUids: Record<string, string[]> },
) {
  const branch = branchSchema.parse(await gateway.getBranch(scope));
  assert.equal(branch.tenantId, scope.tenantId);
  assert.equal(branch.branchId, scope.branchId);
  const classes = (await gateway.getClassList(scope)).map((c) =>
    classSchema.parse(c),
  );
  for (const c of classes) {
    assert.equal(c.tenantId, scope.tenantId);
    assert.equal(c.branchId, scope.branchId);
  }
  const students = [],
    ids = new Set<string>(),
    cursors = new Set<string>();
  let cursor: string | undefined;
  for (let pageNo = 0; ; pageNo++) {
    assert.ok(pageNo < 1000, "Pagination did not terminate");
    const page = await gateway.getStudentsByBranch(scope, cursor);
    assert.ok(page.students.length <= 100);
    let previous = cursor;
    for (const value of page.students) {
      const student = studentSchema.parse(value);
      assert.equal(student.tenantId, scope.tenantId);
      assert.equal(student.branchId, scope.branchId);
      assert.ok(!ids.has(student.studentId), "Duplicate student across pages");
      assert.ok(
        !previous || student.studentId > previous,
        "Students must be strictly ordered",
      );
      previous = student.studentId;
      assert.ok(
        classes.some((c) => c.classId === student.classId),
        "Orphan class reference",
      );
      if (student.transport)
        assert.equal(student.transport.academicYearId, branch.academicYearId);
      const guardians = await gateway.getGuardiansForStudent(
        scope,
        student.studentId,
      );
      assert.ok(guardians.every((g) => typeof g === "string" && g.length > 0));
      assert.equal(
        new Set(guardians).size,
        guardians.length,
        "Duplicate guardian",
      );
      if (expected)
        assert.deepEqual(
          [...guardians].sort(),
          [...(expected.guardianUids[student.studentId] ?? [])].sort(),
        );
      ids.add(student.studentId);
      students.push(student);
    }
    if (page.nextCursor === null) break;
    assert.ok(
      page.students.length > 0 &&
        page.nextCursor === page.students[page.students.length - 1].studentId,
    );
    assert.ok(!cursors.has(page.nextCursor), "Repeated cursor");
    cursors.add(page.nextCursor);
    cursor = page.nextCursor;
  }
  if (expected)
    assert.deepEqual([...ids].sort(), [...expected.studentIds].sort());
  return { branch, classes, students };
}
