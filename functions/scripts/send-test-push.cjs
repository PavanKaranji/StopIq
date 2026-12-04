// Explicit operator tool. Default is payload-only; --send performs one real FCM call.
const fs = require("node:fs");
const { initializeApp } = require("firebase-admin/app");
const { getMessaging } = require("firebase-admin/messaging");
async function main() {
  const args = process.argv.slice(2),
    value = (k) => args[args.indexOf(k) + 1];
  if (!args.includes("--token-file") || !args.includes("--project"))
    throw Error(
      "Usage: node scripts/send-test-push.cjs --project PROJECT --token-file /secure/token.txt [--send]",
    );
  const token = fs.readFileSync(value("--token-file"), "utf8").trim(),
    projectId = value("--project");
  if (!token || projectId.startsWith("demo-"))
    throw Error("Provide a real test-device token and explicit project.");
  const payload = {
    token,
    notification: { title: "StopIQ test", body: "FCM/APNs test notification" },
    android: {
      priority: "high",
      notification: { channelId: "stopiq_transport", icon: "ic_stat_stopiq" },
    },
    apns: { payload: { aps: { sound: "default", badge: 1 } } },
  };
  if (!args.includes("--send")) {
    console.log(
      JSON.stringify({ ...payload, token: "[REDACTED]", dryRun: true }),
    );
    return;
  }
  const app = initializeApp({ projectId });
  try {
    console.log("Accepted message:", await getMessaging(app).send(payload));
  } finally {
    await app.delete();
  }
}
main().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});
