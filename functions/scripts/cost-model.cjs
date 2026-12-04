// Planning model, not a bill/quote. Edit rates for the selected Firebase region and billing SKUs.
const fs = require("node:fs");
const assumptions = {
  buses: 20,
  students: 600,
  schoolDays: 22,
  tripsPerDay: 2,
  tripMinutes: 60,
  gpsSeconds: 5,
  etaSeconds: 10,
  remainingStopsAverage: 5,
  studentsPerBus: 30,
  guardianDevicesPerStudent: 1,
  eventsPerStudentTrip: 6,
  retentionDays: 90,
  pointBytes: 500,
  etaBytes: 1000,
  functionSeconds: 0.15,
  functionGiB: 0.5,
};
const rates = {
  firestoreReadPer100k: 0.06,
  firestoreWritePer100k: 0.18,
  rtdbStoredGB: 5,
  rtdbDownloadedGB: 1,
  functionInvocationsPerMillion: 0.4,
  functionVcpuSecond: 0.000024,
  functionGiBSecond: 0.0000025,
  pubsubPerTiB: 40,
};
function model(schools) {
  const a = assumptions,
    points =
      ((a.buses * a.tripsPerDay * a.tripMinutes * 60) / a.gpsSeconds) *
      a.schoolDays *
      schools,
    notifications =
      a.students *
      a.guardianDevicesPerStudent *
      a.eventsPerStudentTrip *
      a.tripsPerDay *
      a.schoolDays *
      schools;
  const detection = points * (1 + a.gpsSeconds / a.etaSeconds),
    invocations = points * 2.5 + notifications * 2;
  const reads =
      points +
      detection * (a.studentsPerBus + a.remainingStopsAverage + 4) +
      notifications * (a.studentsPerBus + 6),
    writes = points * a.remainingStopsAverage + notifications * 8;
  const storedGB =
    ((points / a.schoolDays) * a.retentionDays * a.pointBytes) / 1e9;
  const parentDownload =
    (a.students *
      a.guardianDevicesPerStudent *
      a.tripsPerDay *
      a.tripMinutes *
      60 *
      a.schoolDays *
      schools *
      (a.pointBytes / a.gpsSeconds + a.etaBytes / a.etaSeconds)) /
    1e9;
  const backendDownload = (detection * (12 * a.pointBytes + a.etaBytes)) / 1e9;
  const downloadedGB = parentDownload + backendDownload;
  const parts = {
    firestoreReads: (reads / 1e5) * rates.firestoreReadPer100k,
    firestoreWrites: (writes / 1e5) * rates.firestoreWritePer100k,
    rtdbStorage: storedGB * rates.rtdbStoredGB,
    rtdbDownload: downloadedGB * rates.rtdbDownloadedGB,
    functions:
      (invocations / 1e6) * rates.functionInvocationsPerMillion +
      invocations *
        a.functionSeconds *
        (rates.functionVcpuSecond + a.functionGiB * rates.functionGiBSecond),
    pubsub: ((notifications * 2 * 1024) / 1024 ** 4) * rates.pubsubPerTiB,
  };
  const subtotal = Object.values(parts).reduce((x, y) => x + y, 0);
  return {
    schools,
    points,
    notifications,
    invocations,
    estimatedFirestoreReads: reads,
    estimatedFirestoreWrites: writes,
    downloadedGB,
    storedGB,
    usd: Object.fromEntries(
      Object.entries(parts).map(([k, v]) => [k, +v.toFixed(2)]),
    ),
    subtotalUSD: +subtotal.toFixed(2),
    with30PercentContingencyUSD: +(subtotal * 1.3).toFixed(2),
  };
}
const report = {
  asOf: "2026-12-02",
  assumptions,
  rates,
  scenarios: [1, 5, 20].map(model),
  limitations: [
    "No free-tier discounts assumed; named transport DB may not receive the project free tier.",
    "Planning rates must be replaced with region-specific SKUs before budget approval.",
    "Excludes ERP SQL/Data Connect baseline, Maps, SMS/OTP, Storage documents/PDF, backups, logs, taxes and support.",
    "Handler latency/read amplification and simultaneous guardian sessions must be measured in staging.",
  ],
};
if (process.argv[2])
  fs.writeFileSync(process.argv[2], JSON.stringify(report, null, 2));
else console.log(JSON.stringify(report, null, 2));
module.exports = { model };
