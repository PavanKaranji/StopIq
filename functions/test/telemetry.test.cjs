const { test } = require("node:test");
const assert = require("node:assert/strict");
const { accumulate, estimate, progress } = require("../lib/telemetry");
test("ETA follows bent polyline, adds dwell and floors smoothed speed", () => {
  const line = [
      { lat: 0, lng: 0 },
      { lat: 0, lng: 0.01 },
      { lat: 0.01, lng: 0.01 },
    ],
    p = { ...line[0], speed: 10, capturedAt: 1000, seq: 1 };
  const stops = [{ ...line[2], stopId: "end", name: "End", sequence: 1 }];
  const eta = estimate(p, stops, line, 10, 1000).end;
  assert.ok(
    eta.distanceRemainingMeters > 2200 && eta.distanceRemainingMeters < 2240,
  );
  assert.ok(eta.etaSeconds >= 220 && eta.etaSeconds < 224);
  assert.ok(estimate(p, stops, line, 0.1, 1000).end.etaSeconds > 1000);
  assert.ok(progress(line[1], line).along > 1100);
});
test("ordered metrics deduplicate retries, smooth speed, reject jumps and count stopped seconds", () => {
  const a = { lat: 0, lng: 0, speed: 0, capturedAt: 1000, seq: 1 };
  const b = { ...a, capturedAt: 31000, seq: 2 };
  const c = { ...b, lng: 0.001, speed: 10, capturedAt: 41000, seq: 3 };
  const metrics = accumulate([c, b, a, a]);
  assert.equal(metrics.stationarySeconds, 30);
  assert.ok(metrics.distanceMeters > 110 && metrics.distanceMeters < 112);
  assert.deepEqual(accumulate([a, b, c], metrics), metrics);
  assert.ok(metrics.smoothedSpeed > 0 && metrics.smoothedSpeed < 10);
  assert.equal(
    accumulate([{ ...c, lng: 100, seq: 4, capturedAt: 42000 }], metrics)
      .distanceMeters,
    metrics.distanceMeters,
  );
});
