const { config, json, password, ports, until } = require("./common.cjs");
const origin = "http://127.0.0.1:5001/demo-stopiq/us-central1",
  auth = "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1";
async function custom(result) {
  const session = await json(
    `${auth}/accounts:signInWithCustomToken?key=demo-only`,
    { token: result.customToken, returnSecureToken: true },
  );
  return { ...session, grantExpiresAt: result.grantExpiresAt };
}
async function erpLogin(email, role, scope) {
  const erp = await json(
    "http://127.0.0.1:4100/api/integrations/stopiq/v1/identity/login",
    { email, password },
    { "x-vidya-client": role === "parent" ? "mobile" : "web" },
  );
  const options = await json(
    "http://127.0.0.1:4100/api/integrations/stopiq/v1/identity/options",
    {},
    { authorization: `Bearer ${erp.accessToken}` },
  );
  const selected =
    options.scopes.find((x) => x.branchName === scope.name) ??
    (options.scopes.length === 1 ? options.scopes[0] : null);
  if (!selected) throw Error("Choose a named demo scope");
  const assertion = await json(
    "http://127.0.0.1:4100/api/integrations/stopiq/v1/identity/assertions",
    { scopeKey: selected.scopeKey },
    { authorization: `Bearer ${erp.accessToken}` },
  );
  return custom(
    await json(origin + "/stopiqExchangeErpIdentity", {
      assertion: assertion.assertion,
    }),
  );
}
async function phoneLogin(driver) {
  const verify = await json(
    auth + "/accounts:sendVerificationCode?key=demo-only",
    { phoneNumber: driver.phone },
  );
  const proof = await json(
    auth + "/accounts:signInWithPhoneNumber?key=demo-only",
    {
      sessionInfo: verify.sessionInfo,
      code: driver.code,
      returnSecureToken: true,
    },
  );
  const options = await json(
    origin + "/stopiqExchangeDriverPhone",
    {},
    { authorization: `Bearer ${proof.idToken}` },
  );
  const expected = require("node:crypto")
    .createHash("sha256")
    .update(JSON.stringify([driver.subject, driver.tenantId, driver.branchId]))
    .digest("hex");
  const selected =
    options.scopes.find((x) => x.scopeKey === expected) ??
    (options.scopes.length === 1 ? options.scopes[0] : null);
  if (!selected) throw Error("Demo driver scope missing");
  return custom(
    await json(
      origin + "/stopiqExchangeDriverPhone",
      { scopeKey: selected.scopeKey },
      { authorization: `Bearer ${proof.idToken}` },
    ),
  );
}
async function call(name, data, token) {
  const r = await json(
    origin + "/" + name,
    { data },
    { authorization: `Bearer ${token}` },
  );
  return r.result;
}
module.exports = { erpLogin, phoneLogin, call };
