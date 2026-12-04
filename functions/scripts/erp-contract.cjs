// Read-only contract runner. Real connector runs require an explicit synthetic staging manifest.
const fs = require("node:fs");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { createErpGateway } = require("../lib/erp/gateway");
const { verifyErpContract } = require("../lib/erp/contract");
async function main() {
  const manifest = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
  const project = process.env.GCLOUD_PROJECT;
  if (
    project !== "demo-stopiq" &&
    (!project?.endsWith("-staging") ||
      manifest.environment !== "staging" ||
      manifest.projectId !== project ||
      !manifest.synthetic)
  )
    throw Error(
      "Only demo emulator or explicitly named synthetic staging contracts are allowed",
    );
  initializeApp({ projectId: project });
  const gateway = createErpGateway(getFirestore("transport"));
  for (const fixture of manifest.scopes) {
    const result = await verifyErpContract(
      gateway,
      fixture.scope,
      fixture.expected,
    );
    console.log(
      JSON.stringify({
        scope: fixture.scope,
        students: result.students.length,
        classes: result.classes.length,
        status: "passed",
      }),
    );
  }
}
main()
  .then(() => process.exit(0))
  .catch(() => {
    console.error(
      "ERP contract failed. Inspect locally; do not log ERP payloads.",
    );
    process.exit(1);
  });
