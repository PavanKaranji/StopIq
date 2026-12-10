const assert = require("node:assert/strict"),
  fs = require("node:fs");
const doc = JSON.parse(
  fs.readFileSync(
    require("node:path").join(__dirname, "../../docs/erp.openapi.json"),
    "utf8",
  ),
);
assert.equal(doc.openapi, "3.1.0");
const operations = Object.values(doc.paths)
  .flatMap((p) => Object.values(p))
  .map((o) => o.operationId);
for (const name of [
  "loginTransportCredentials",
  "discoverTransportScopes",
  "getDriverPhoneScope",
  "getBranch",
  "listStudentsByBranch",
  "getGuardiansForStudent",
  "getClassList",
  "getStudentTransport",
  "assignStudentTransport",
  "listTransportEligibleStaff",
  "getCurrentTransportIdentity",
  "issueTransportIdentityAssertion",
  "receiveErpOutbox",
  "exchangeErpIdentity",
  "emergencyRevokeTransport",
  "listTransportAccess",
  "setTransportCapability",
  "registerTransportDriver",
  "issueDriverPhoneAssertion",
  "exchangeDriverPhone",
  "revokeTransportSession",
])
  assert.ok(operations.includes(name), name);
assert.equal(new Set(operations).size, operations.length);
function walk(value) {
  if (!value || typeof value !== "object") return;
  for (const [key, v] of Object.entries(value)) {
    if (key === "$ref") {
      assert.ok(v.startsWith("#/components/schemas/"));
      assert.ok(doc.components.schemas[v.split("/").at(-1)], v);
    } else walk(v);
  }
}
walk(doc);
for (const field of ["revision", "updatedAt", "transport", "photoUrl"])
  assert.ok(doc.components.schemas.Student.required.includes(field));
assert.equal(
  doc.components.schemas.ExchangeResult.properties.expiresIn.const,
  300,
);
assert.ok(
  doc.paths["/api/integrations/stopiq/v1/identity/assertions"].post.security[0]
    .erpSession,
);
assert.ok(
  !fs.existsSync(
    require("node:path").join(
      __dirname,
      "../../integrations/vidyanexus/dataconnect",
    ),
  ),
);
console.log(
  "PASS B5: 21 API operations, schema references, identity scopes, revisions, token expiry and retirement checked. This is structural validation, not ERP implementation certification.",
);

assert.ok(
  !fs
    .readFileSync(
      require("node:path").join(__dirname, "../src/index.ts"),
      "utf8",
    )
    .includes("export { onErpTransportChange"),
);
