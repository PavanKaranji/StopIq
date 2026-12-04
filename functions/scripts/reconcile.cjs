const { getApps, initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getDatabase } = require("firebase-admin/database");
const { assertEmulators } = require("./seed.cjs");
const { EmulatorErpGateway } = require("../lib/erp/gateway");
const { ErpSyncService } = require("../lib/erp/sync");
assertEmulators();
process.env.GCLOUD_PROJECT ??= "demo-stopiq";
const app =
  getApps()[0] ||
  initializeApp({
    projectId: "demo-stopiq",
    databaseURL: "http://127.0.0.1:9000?ns=demo-stopiq-default-rtdb",
  });
const db = getFirestore(app, "transport");
new ErpSyncService(db, getDatabase(app), new EmulatorErpGateway(db))
  .reconcileRegistered("manual-emulator-reconcile")
  .then((result) => {
    console.log(JSON.stringify(result));
    process.exit(0);
  })
  .catch((e) => {
    console.error(e);
    process.exit(1);
  });
