// Run under emulators:exec with auth, functions, firestore and database enabled.
const assert = require("node:assert/strict");
const { seed } = require("./seed.cjs");
async function main() {
  const { app, db, rt } = await seed();
  try {
    const response = await fetch(
      "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-only",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "driver1@demo.stopiq.test",
          password: "Emulator-only-123!",
          returnSecureToken: true,
        }),
      },
    );
    assert.equal(response.status, 200);
    const { idToken } = await response.json();
    async function call(name, data, token = idToken) {
      const result = await fetch(
        `http://127.0.0.1:5001/demo-stopiq/us-central1/${name}`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            ...(token ? { Authorization: `Bearer ${token}` } : {}),
          },
          body: JSON.stringify({ data }),
        },
      );
      return { status: result.status, body: await result.json() };
    }
    assert.equal(
      (
        await call(
          "startTrip",
          { busId: "bus1", type: "pickup", commandId: "unauthenticated" },
          null,
        )
      ).status,
      401,
    );
    assert.equal(
      (await call("setRoleAndSchool", { role: "transport_admin" })).status,
      403,
    );
    const start = await call("startTrip", {
      busId: "bus1",
      type: "pickup",
      commandId: "smokeTrip",
    });
    assert.equal(start.status, 200, JSON.stringify(start.body));
    const tripId = start.body.result.tripId;
    assert.equal(
      (await rt.ref(`liveTrips/tenantA/${tripId}/access/status`).get()).val(),
      "active",
      "Functions must grant access in the same RTDB instance used by clients",
    );
    const mark = await call("markAttendance", {
      tripId,
      stopId: "stop1",
      studentIds: ["erp_student_1_1"],
      status: "boarded",
      expectedStatus: "not_boarded",
      bulk: false,
      commandId: "smokeBoard",
    });
    assert.equal(mark.status, 200, JSON.stringify(mark.body));
    await require("node:util").promisify(
      require("node:child_process").execFile,
    )(
      process.execPath,
      ["scripts/replay-gps.cjs", "--limit", "3", "--interval", "1000"],
      { timeout: 45000 },
    );
    const etaUntil = Date.now() + 30000;
    let eta;
    while (Date.now() < etaUntil) {
      eta = (await rt.ref(`liveTrips/tenantA/${tripId}/eta`).get()).val();
      if (eta?.stops?.stop1) break;
      await new Promise((resolve) => setTimeout(resolve, 200));
    }
    assert.ok(
      eta?.stops?.stop1,
      "Authenticated replay must invoke the actual RTDB ETA trigger",
    );
    assert.equal(
      (await rt.ref(`liveTrips/tenantA/${tripId}/position/seq`).get()).val(),
      3,
    );
    assert.equal(
      (
        await call("advanceStop", {
          tripId,
          stopId: "stop1",
          status: "completed",
        })
      ).status,
      200,
    );
    console.log(
      "PASS: authenticated GPS replay -> real RTDB trigger -> server ETA -> ordered stop completion.",
    );
    assert.equal((await call("endTrip", { tripId })).status, 200);
    const trip = await db
      .doc(`tenants/tenantA/branches/branchA/trips/${tripId}`)
      .get();
    assert.equal(trip.data().status, "completed");
    await db
      .doc("_erpFixtures/tenantA_branchB/students/erp_student_3_1")
      .update({ displayName: "PubSub source change", revision: 2 });
    await db.doc("_erpFixtures/tenantA_branchB").update({ revision: 2 });
    const message = {
      tenantId: "tenantA",
      branchId: "branchB",
      eventId: "smoke-pubsub",
      entity: "student",
      studentId: "erp_student_3_1",
    };
    const publish = await fetch(
      "http://127.0.0.1:8085/v1/projects/demo-stopiq/topics/vidyanexus-erp-changes:publish",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          messages: [
            { data: Buffer.from(JSON.stringify(message)).toString("base64") },
          ],
        }),
      },
    );
    assert.equal(publish.status, 200, await publish.text());
    const until = Date.now() + 30000;
    let changed = false;
    while (Date.now() < until) {
      const student = await db
        .doc("tenants/tenantA/branches/branchB/students/erp_student_3_1")
        .get();
      if (student.data().displayName === "PubSub source change") {
        changed = true;
        break;
      }
      await new Promise((resolve) => setTimeout(resolve, 200));
    }
    assert.equal(
      changed,
      true,
      "PubSub ERP change must refresh the transport snapshot",
    );
    console.log(
      "PASS: real Pub/Sub emulator delivery -> ERP gateway -> student snapshot sync.",
    );
    console.log(
      "PASS: Auth sign-in, callable authorization, trip start, attendance and end over HTTP.",
    );
  } finally {
    await app.delete();
  }
}
main()
  .then(() => process.exit(0))
  .catch((e) => {
    console.error(e);
    process.exit(1);
  });
