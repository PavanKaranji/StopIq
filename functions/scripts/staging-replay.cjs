// Requires previously provisioned SYNTHETIC staging trips. Does not create users or deploy.
const fs = require("node:fs");
async function main() {
  const m = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
  if (
    m.environment !== "staging" ||
    !m.projectId?.endsWith("-staging") ||
    !m.tenantId?.startsWith("rehearsal_") ||
    m.drivers?.length !== 20 ||
    m.students !== 600 ||
    !m.databaseUrl?.startsWith(`https://${m.projectId}`)
  )
    throw Error(
      "Explicit synthetic 20-bus/600-student staging manifest required",
    );
  const endpoint = `https://${m.region || "us-central1"}-${m.projectId}.cloudfunctions.net/transportSystemHealth`;
  async function health() {
    const r = await fetch(endpoint, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${m.adminIdToken}`,
        "X-Firebase-AppCheck": m.appCheckToken,
      },
      body: '{"data":{}}',
    });
    if (!r.ok) throw Error("Staging health check failed");
    const h = (await r.json()).result;
    if (h.notificationSending !== false)
      throw Error("Staging must attest notification sending is disabled");
    return h;
  }
  const initial = await health(),
    latencies = [],
    start = Date.now();
  for (let tick = 1; tick <= 12; tick++) {
    await health();
    await Promise.all(
      m.drivers.map(async (d) => {
        if (!d.tripId?.startsWith("rehearsal_"))
          throw Error("Synthetic trip IDs required");
        const p = {
          tenantId: m.tenantId,
          branchId: m.branchId,
          tripId: d.tripId,
          pointId: `stage_${tick}`,
          seq: tick,
          capturedAt: Date.now(),
          ts: Date.now(),
          lat: 13.01 - tick * 0.0005,
          lng: 77,
          speed: 8,
          heading: 180,
          accuracy: 5,
          status: "en_route",
        };
        const at = Date.now();
        const r = await fetch(
          `${m.databaseUrl}/liveTrips/${m.tenantId}/${d.tripId}.json?auth=${encodeURIComponent(d.idToken)}`,
          {
            method: "PATCH",
            headers: {
              "Content-Type": "application/json",
              "X-Firebase-AppCheck": m.appCheckToken,
            },
            body: JSON.stringify({ position: p, [`points/${p.pointId}`]: p }),
          },
        );
        if (!r.ok) throw Error(`Telemetry denied (${r.status})`);
        latencies.push(Date.now() - at);
      }),
    );
    if (tick < 12) await new Promise((r) => setTimeout(r, 5000));
  }
  latencies.sort((a, b) => a - b);
  fs.writeFileSync(
    process.argv[3] || "/tmp/stopiq-staging-load.json",
    JSON.stringify(
      {
        projectId: m.projectId,
        atomicWrites: 240,
        seconds: (Date.now() - start) / 1000,
        p95WriteMs: latencies[Math.floor(latencies.length * 0.95)],
        initial,
        final: await health(),
        note: "Export Cloud Monitoring invocation/latency/PubSub metrics separately; client latency is not function latency.",
      },
      null,
      2,
    ),
  );
}
main().catch(() => {
  console.error("Staging rehearsal failed; tokens and payloads omitted.");
  process.exitCode = 1;
});
