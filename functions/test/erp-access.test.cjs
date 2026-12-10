const { test, before, after } = require("node:test"),
  assert = require("node:assert/strict");
const { seed } = require("../scripts/seed.cjs");
const { mockErp } = require("./fixtures/erp-server.cjs");
const { IdentityBridge, emulatorTokenSigner } = require("../lib/erp/bridge");
const { exchangeDriverPhone, accessHandler } = require("../lib/erp/access");
const { OutboxReceiver } = require("../lib/erp/inbound");
let state, f, bridge, phoneToken, phoneUid;
const phone = "+15555550123";
async function authPost(operation, body) {
  const r = await fetch(
    `http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:${operation}?key=synthetic`,
    {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(body),
    },
  );
  assert.equal(r.status, 200, await r.clone().text());
  return r.json();
}
before(async () => {
  state = await seed();
  f = await mockErp();
  f.state.identity = {
    ...f.state.identity,
    role: "driver",
    guardianLinks: [],
    revision: 1,
  };
  await state.db
    .doc("erpSyncScopes/tenantA_branchA")
    .set({ ...f.scope, enabled: true });
  bridge = new IdentityBridge(
    state.db,
    state.rt,
    state.auth,
    f.keys,
    "stopiq:demo-stopiq",
    async (s) => ({ ...f.state.identity, ...s }),
    async () => {},
    emulatorTokenSigner(),
  );
  const challenge = await authPost("sendVerificationCode", {
    phoneNumber: phone,
  });
  const codes = await (
    await fetch(
      "http://127.0.0.1:9099/emulator/v1/projects/demo-stopiq/verificationCodes",
    )
  ).json();
  const code = codes.verificationCodes.find(
    (c) => c.sessionInfo === challenge.sessionInfo,
  ).code;
  const signed = await authPost("signInWithPhoneNumber", {
    sessionInfo: challenge.sessionInfo,
    code,
  });
  phoneToken = signed.idToken;
  phoneUid = signed.localId;
});
after(async () => {
  if (state && f) {
    for (const name of [
      "bridgeAccess",
      "erpBridgeIdentities",
      "erpIdentityLocks",
      "erpPhoneSessions",
    ])
      await state.db.doc(`${name}/${f.firebaseUid}`).delete();
    await state.rt.ref(`bridgeAccess/${f.firebaseUid}`).remove();
    await state.auth.deleteUser(f.firebaseUid).catch(() => {});
    if (phoneUid) await state.auth.deleteUser(phoneUid).catch(() => {});
  }
  await f?.close();
  await state?.app.delete();
});
const gateway = {
  async driverAssertion(s, p) {
    if (
      s.tenantId !== f.scope.tenantId ||
      s.branchId !== f.scope.branchId ||
      p !== phone
    )
      throw Error("scope_denied");
    return f.token("identity");
  },
};
test("B3 endpoints default OFF", async () => {
  const previous = process.env.STOPIQ_ACCESS_ENABLED;
  delete process.env.STOPIQ_ACCESS_ENABLED;
  let status;
  try {
    await accessHandler("phone", () => {
      throw Error("must not construct runtime");
    })(
      { method: "POST", body: {}, headers: {} },
      {
        setHeader() {},
        status(n) {
          status = n;
          return { json() {} };
        },
      },
    );
    assert.equal(status, 404);
  } finally {
    if (previous !== undefined) process.env.STOPIQ_ACCESS_ENABLED = previous;
  }
});
test("B3 real emulator phone proof checks tenant and role, rejects forged proof", async () => {
  const result = await exchangeDriverPhone(
    state.auth,
    gateway,
    bridge,
    phoneToken,
    f.scope,
  );
  assert.equal(result.uid, f.firebaseUid);
  await assert.rejects(
    exchangeDriverPhone(state.auth, gateway, bridge, phoneToken, {
      ...f.scope,
      tenantId: "foreign",
    }),
  );
  await assert.rejects(
    exchangeDriverPhone(state.auth, gateway, bridge, "forged", f.scope),
    /invalid_phone_session/,
  );
  const custom = await state.auth.createCustomToken(phoneUid);
  const signed = await authPost("signInWithCustomToken", {
    token: custom,
    returnSecureToken: true,
  });
  await assert.rejects(
    exchangeDriverPhone(state.auth, gateway, bridge, signed.idToken, f.scope),
    /phone_auth_required/,
  );
});
test("B4 phone exchange preserves ERP grant denial but not credential failures or outages", async () => {
  const { ErpHttpError } = require("../lib/erp/http");
  const previous = process.env.STOPIQ_ACCESS_ENABLED;
  process.env.STOPIQ_ACCESS_ENABLED = "true";
  try {
    for (const upstream of [403, 401, 503]) {
      let status,
        value,
        minted = false;
      const denyingGateway = {
        options: { scopes: [f.scope] },
        async driverOption() {
          return {
            ...f.scope,
            scopeKey: "a".repeat(64),
            displayName: "Driver",
            schoolName: "School",
            branchName: "North",
            roles: ["driver"],
          };
        },
        async driverAssertion() {
          throw new ErpHttpError(upstream, "request_failed");
        },
      };
      const noMintBridge = {
        ...bridge,
        db: state.db,
        async exchange() {
          minted = true;
          throw Error("must not mint");
        },
      };
      await accessHandler("phone", () => ({
        bridge: noMintBridge,
        gateway: denyingGateway,
      }))(
        {
          method: "POST",
          body: { scopeKey: "a".repeat(64) },
          headers: { authorization: `Bearer ${phoneToken}` },
        },
        {
          setHeader() {},
          status(n) {
            status = n;
            return {
              json(v) {
                value = v;
              },
            };
          },
        },
      );
      assert.equal(status, upstream === 403 ? 403 : 503);
      assert.equal(
        value.error.code,
        upstream === 403 ? "driver_access_denied" : "dependency_unavailable",
      );
      assert.equal(value.error.retryable, upstream !== 403);
      assert.equal(minted, false);
    }
  } finally {
    if (previous === undefined) delete process.env.STOPIQ_ACCESS_ENABLED;
    else process.env.STOPIQ_ACCESS_ENABLED = previous;
  }
});
test("B3 assertions reject expiry/replay and driver revoked mid-trip cannot flush telemetry", async () => {
  const token = f.token("identity");
  const result = await bridge.exchange(token, f.scope);
  await assert.rejects(bridge.exchange(token, f.scope), /assertion_replayed/);
  const now = Math.floor(Date.now() / 1000);
  await assert.rejects(
    bridge.exchange(
      f.token("identity", { iat: now - 61, exp: now - 1 }),
      f.scope,
    ),
  );
  const signed = await authPost("signInWithCustomToken", {
    token: result.customToken,
    returnSecureToken: true,
  });
  const trip = "b3-live";
  await state.rt.ref(`liveTrips/tenantA/${trip}/access`).set({
    ...f.scope,
    driverId: f.firebaseUid,
    status: "active",
    expiresAt: Date.now() + 3600000,
  });
  const write = async (seq) =>
    fetch(
      `http://127.0.0.1:9000/liveTrips/tenantA/${trip}.json?ns=demo-stopiq-default-rtdb&auth=${encodeURIComponent(signed.idToken)}`,
      {
        method: "PATCH",
        headers: { "content-type": "application/json" },
        body: JSON.stringify(
          ((data) => ({ position: data, [`points/${data.pointId}`]: data }))({
            ...f.scope,
            tripId: trip,
            lat: 12,
            lng: 77,
            speed: 2,
            heading: 0,
            ts: { ".sv": "timestamp" },
            capturedAt: Date.now(),
            accuracy: 5,
            status: "en_route",
            seq,
            pointId: String(seq).padStart(12, "0"),
          }),
        ),
      },
    );
  const allowed = await write(1);
  assert.equal(allowed.status, 200, await allowed.text());
  f.state.identity = { ...f.state.identity, active: false, revision: 2 };
  const receiver = new OutboxReceiver(
    state.db,
    f.keys,
    "stopiq:demo-stopiq",
    async () => {},
    async () => bridge.invalidate(f.state.identity),
  );
  await receiver.receive(
    f.token("outbox", {
      entity: "identity",
      subject: f.subject,
      eventId: "b3-revoke",
      revision: 2,
    }),
  );
  assert.equal((await write(2)).status, 401);
  await assert.rejects(
    exchangeDriverPhone(state.auth, gateway, bridge, phoneToken, f.scope),
    /identity_changed_or_revoked/,
  );
  const position = (
    await state.rt.ref(`liveTrips/tenantA/${trip}/position`).get()
  ).val();
  assert.equal(position.seq, 1);
});
test("B3 disabled phone account cannot exchange", async () => {
  await state.auth.updateUser(phoneUid, { disabled: true });
  await assert.rejects(
    exchangeDriverPhone(state.auth, gateway, bridge, phoneToken, f.scope),
    /invalid_phone_session|phone_session_revoked/,
  );
});
test("B3 logout is scoped to the authenticated uid and revokes server grants", async () => {
  const before = process.env.STOPIQ_ACCESS_ENABLED;
  process.env.STOPIQ_ACCESS_ENABLED = "true";
  try {
    f.state.identity = { ...f.state.identity, active: true, revision: 3 };
    const minted = await bridge.exchange(f.token("identity"), f.scope);
    const signed = await authPost("signInWithCustomToken", {
      token: minted.customToken,
      returnSecureToken: true,
    });
    const call = async (body) => {
      let status, value;
      await accessHandler("logout", () => ({ bridge, gateway }))(
        {
          method: "POST",
          body,
          headers: { authorization: `Bearer ${signed.idToken}` },
        },
        {
          setHeader() {},
          status(n) {
            status = n;
            return {
              json(v) {
                value = v;
              },
            };
          },
        },
      );
      return { status, value };
    };
    assert.equal((await call({ uid: "someone-else" })).status, 422);
    assert.equal(
      (await state.db.doc(`bridgeAccess/${f.firebaseUid}`).get()).data().active,
      true,
    );
    assert.equal((await call({})).status, 200);
    assert.equal(
      (await state.db.doc(`bridgeAccess/${f.firebaseUid}`).get()).data().active,
      false,
    );
    assert.equal(
      (await state.rt.ref(`bridgeAccess/${f.firebaseUid}/active`).get()).val(),
      false,
    );
  } finally {
    if (before === undefined) delete process.env.STOPIQ_ACCESS_ENABLED;
    else process.env.STOPIQ_ACCESS_ENABLED = before;
  }
});

test("B5 phone discovery derives registration; rejects client scope IDs and forged choices", async () => {
  const { discoverDriverScopes } = require("../lib/erp/access");
  const option = {
    ...f.scope,
    scopeKey: "b".repeat(64),
    displayName: "Driver",
    schoolName: "School",
    branchName: "North",
    roles: ["driver"],
  };
  const g = {
    options: { scopes: [f.scope] },
    driverOption: async (s, p) => {
      assert.deepEqual(s, f.scope);
      assert.equal(p, phone);
      return option;
    },
  };
  // This test runs after the revocation drill: create a new valid phone proof.
  await state.auth.updateUser(phoneUid, { disabled: false });
  const challenge = await authPost("sendVerificationCode", {
    phoneNumber: phone,
  });
  const codes = await (
    await fetch(
      "http://127.0.0.1:9099/emulator/v1/projects/demo-stopiq/verificationCodes",
    )
  ).json();
  const code = codes.verificationCodes.find(
    (c) => c.sessionInfo === challenge.sessionInfo,
  ).code;
  const proof = await authPost("signInWithPhoneNumber", {
    sessionInfo: challenge.sessionInfo,
    code,
    returnSecureToken: true,
  });
  const found = await discoverDriverScopes(state.auth, g, proof.idToken);
  assert.deepEqual(found.choices, [option]);
  const before = process.env.STOPIQ_ACCESS_ENABLED;
  process.env.STOPIQ_ACCESS_ENABLED = "true";
  try {
    for (const [body, expected] of [
      [{ tenantId: "forged" }, 422],
      [{ branchId: "forged" }, 422],
      [{ role: "transport_admin" }, 422],
      [{ phone: "+15555550999" }, 422],
      [{ scopeKey: "c".repeat(64) }, 403],
      [{}, 200],
    ]) {
      let status, value;
      await accessHandler("phone", () => ({ bridge, gateway: g }))(
        {
          method: "POST",
          body,
          headers: { authorization: "Bearer " + proof.idToken },
        },
        {
          setHeader() {},
          status(n) {
            status = n;
            return {
              json(v) {
                value = v;
              },
            };
          },
        },
      );
      assert.equal(status, expected);
      if (expected === 403)
        assert.equal(value.error.code, "scope_not_available");
      if (status === 200) {
        assert.equal(value.scopes[0].schoolName, "School");
        assert.ok(!("tenantId" in value.scopes[0]));
      }
    }
    // A valid phone proof still cannot bypass the per-UID discovery limiter.
    const { fingerprint } = require("../lib/erp/signed");
    const rateRef = state.db.doc(`erpAccessRates/${fingerprint(phoneUid)}`);
    await rateRef.set({ minute: Math.floor(Date.now() / 60000), count: 30 });
    let limitedStatus, limitedBody;
    await accessHandler("phone", () => ({
      bridge,
      gateway: {
        ...g,
        driverOption: async () => {
          assert.fail("rate limit must precede ERP lookup");
        },
      },
    }))(
      {
        method: "POST",
        body: {},
        headers: { authorization: "Bearer " + proof.idToken },
      },
      {
        setHeader() {},
        status(n) {
          limitedStatus = n;
          return {
            json(v) {
              limitedBody = v;
            },
          };
        },
      },
    );
    assert.equal(limitedStatus, 429);
    assert.deepEqual(limitedBody, {
      error: { code: "rate_limited", retryable: true },
    });
    await rateRef.delete();
  } finally {
    if (before === undefined) delete process.env.STOPIQ_ACCESS_ENABLED;
    else process.env.STOPIQ_ACCESS_ENABLED = before;
  }
});
