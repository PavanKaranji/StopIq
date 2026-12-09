// Local regression check for every account documented in DEMO.md. Never prints tokens.
const assert = require("node:assert/strict");
const c = require("./common.cjs");
c.activate(c.config());
const { erpLogin, phoneLogin } = require("./session.cjs");
const { login } = require("./seed.cjs");
async function main() {
  const a = c.read("accounts.json"),
    results = [];
  for (const b of a.branches) {
    const session = await login(b.branchAdminEmail);
    assert.ok(session.accessToken);
    results.push({
      account: b.branchAdminEmail,
      role: "branch admin (ERP web only)",
      status: "passed",
    });
  }
  const entries = [
    ...a.parents.map((p) => ({ ...p, role: "parent" })),
    ...a.branches.map((b) => ({
      ...b,
      email: b.adminEmail,
      role: "transport_admin",
      tenantId: c.tenantId,
    })),
    ...a.drivers.map((d) => ({ ...d, role: "driver" })),
  ];
  for (const account of entries) {
    const session =
      account.role === "driver"
        ? await phoneLogin(account)
        : await erpLogin(account.email, account.role, account);
    const claims = JSON.parse(
      Buffer.from(session.idToken.split(".")[1], "base64url"),
    ).transport;
    assert.equal(claims.tenantId, account.tenantId);
    assert.equal(claims.branchId, account.branchId);
    assert.equal(claims.role, account.role);
    assert.ok(claims.expiresAt > Date.now());
    if (account.role === "parent") assert.ok(claims.guardianOf.length > 0);
    results.push({
      account: account.email ?? account.phone,
      tenantId: claims.tenantId,
      branchId: claims.branchId,
      role: claims.role,
      status: "passed",
    });
  }
  c.save("login-evidence.json", { node: process.version, results });
  console.log(
    JSON.stringify(
      { node: process.version, passed: results.length, results },
      null,
      2,
    ),
  );
}
main().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});
