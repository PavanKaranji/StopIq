const test = require("node:test"),
  assert = require("node:assert/strict");
const { mockErp } = require("./fixtures/erp-server.cjs");
const {
  exchangeDerivedAssertion,
  integrationHandler,
} = require("../lib/erp/endpoints");
test("B5 assertion exchange derives signed scope and rejects client IDs before runtime", async (t) => {
  const f = await mockErp();
  t.after(() => f.close());
  let selected;
  const bridge = {
    keys: f.keys,
    audience: "stopiq:demo-stopiq",
    exchange: async (token, scope) => {
      selected = scope;
      return { uid: f.firebaseUid };
    },
  };
  await exchangeDerivedAssertion(bridge, f.token("identity"));
  assert.deepEqual(selected, f.scope);
  await assert.rejects(exchangeDerivedAssertion(bridge, "forged"));
  for (const field of ["tenantId", "branchId", "role"]) {
    let status;
    await integrationHandler("identity", () => {
      throw Error("must not access runtime");
    })(
      {
        method: "POST",
        body: { assertion: f.token("identity"), [field]: "forged" },
      },
      {
        setHeader() {},
        status(n) {
          status = n;
          return { json() {} };
        },
      },
    );
    assert.equal(status, 422);
  }
});

test("B5 phone discovery distinguishes missing/revoked grants and fails closed on service outages", async () => {
  const { discoverDriverScopes } = require("../lib/erp/access");
  const { ErpHttpError } = require("../lib/erp/http");
  const auth = {
    verifyIdToken: async () => ({
      uid: "proof",
      firebase: { sign_in_provider: "phone" },
      phone_number: "+15555550123",
    }),
    getUser: async () => ({ disabled: false, phoneNumber: "+15555550123" }),
  };
  for (const [code, expected] of [
    ["driver_not_registered", "no_transport_access"],
    ["identity_revoked", "identity_revoked"],
    ["request_failed", "request_failed"],
  ]) {
    const gateway = {
      options: { scopes: [{ tenantId: "tenant", branchId: "branch" }] },
      driverOption: async () => {
        throw new ErpHttpError(403, code);
      },
    };
    await assert.rejects(
      discoverDriverScopes(auth, gateway, "synthetic"),
      new RegExp(expected),
    );
  }
});

test("B5.1 phone lookup never runs before verified phone ownership", async () => {
  const { discoverDriverScopes } = require("../lib/erp/access");
  let lookups = 0;
  const gateway = {
    options: { scopes: [{ tenantId: "tenant", branchId: "branch" }] },
    driverOption: async () => {
      lookups++;
      throw Error("must not resolve phone");
    },
  };
  for (const mode of [
    "invalid",
    "password",
    "missing-phone",
    "disabled",
    "changed-phone",
  ]) {
    const auth = {
      verifyIdToken: async () => {
        if (mode === "invalid") throw Error("invalid token");
        return {
          uid: "synthetic",
          firebase: {
            sign_in_provider: mode === "password" ? "password" : "phone",
          },
          phone_number: mode === "missing-phone" ? undefined : "+15555550123",
        };
      },
      getUser: async () => ({
        disabled: mode === "disabled",
        phoneNumber: mode === "changed-phone" ? "+15555550999" : "+15555550123",
      }),
    };
    await assert.rejects(discoverDriverScopes(auth, gateway, "synthetic"));
  }
  assert.equal(lookups, 0);
});
