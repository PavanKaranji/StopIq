// Syntax/contract validation only. Compile and exercise authorization in the host ERP service.
const { parse, Kind } = require("graphql");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const root = path.resolve(__dirname, "../../integrations/vidyanexus/archive");
const schema = parse(
  fs.readFileSync(
    path.join(root, "dataconnect/schema/student_transport.gql"),
    "utf8",
  ),
);
assert.equal(schema.definitions.length, 1);
const table = schema.definitions[0];
assert.equal(table.name.value, "StudentTransport");
assert.deepEqual(
  table.fields.map((f) => f.name.value).sort(),
  [
    "studentId",
    "tenantId",
    "branchId",
    "routeId",
    "pickupStopId",
    "dropStopId",
    "academicYearId",
    "status",
  ].sort(),
);
for (const file of ["queries.gql", "mutations.gql"]) {
  const text = fs.readFileSync(
    path.join(root, "dataconnect/transport-connector", file),
    "utf8",
  );
  for (const definition of parse(text).definitions) {
    assert.equal(definition.kind, Kind.OPERATION_DEFINITION);
    const auth = definition.directives.find((d) => d.name.value === "auth");
    assert.ok(auth);
    if (file === "mutations.gql") {
      assert.equal(
        auth.arguments.find((a) => a.name.value === "level").value.value,
        "NO_ACCESS",
      );
    } else {
      const expr = auth.arguments.find((a) => a.name.value === "expr").value
        .value;
      assert.ok(expr.includes("transport.role == 'transport_admin'"));
    }
    assert.ok(
      !definition.variableDefinitions.some((v) =>
        ["tenantId", "branchId"].includes(v.variable.name.value),
      ),
    );
  }
  assert.ok(text.includes("auth.token.transport.tenantId"));
  assert.ok(text.includes("auth.token.transport.branchId"));
}
const reads = parse(
  fs.readFileSync(
    path.join(root, "erp-query-templates/required-reads.gql.template"),
    "utf8",
  ),
);
assert.deepEqual(
  reads.definitions.map((d) => d.name.value).sort(),
  [
    "StopIQGetStudentsByBranch",
    "StopIQGetGuardiansForStudent",
    "StopIQGetBranch",
    "StopIQGetClassList",
  ].sort(),
);
assert.ok(reads.definitions.every((d) => d.operation === "query"));
console.log(
  "ARCHIVE ONLY: additive StudentTransport schema, scoped admin operations and four read-only ERP query templates parse and match contracts. Host compilation/authorization remains required.",
);

const operations = parse(
  fs.readFileSync(
    path.join(root, "m5-operations/operations.gql.template"),
    "utf8",
  ),
);
assert.deepEqual(
  operations.definitions.map((d) => d.name.value),
  ["StopIQGetStaff", "StopIQAssignStudentTransportBatch"],
);
for (const d of operations.definitions)
  assert.equal(
    d.directives.find((x) => x.name.value === "auth").arguments[0].value.value,
    "NO_ACCESS",
  );
const assignment = operations.definitions[1];
assert.ok(assignment.directives.some((x) => x.name.value === "transaction"));
assert.equal(
  assignment.selectionSet.selections[0].name.value,
  "studentTransport_upsertMany",
);
console.log(
  "ARCHIVE ONLY: M5 server-only staff/batch-assignment contracts parse; ERP host compilation remains required.",
);
