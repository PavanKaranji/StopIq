// Test-only fixed codes. The Auth emulator has no console test-number configuration.
// Patch the in-memory code generator in this local CLI process; installed files stay untouched.
const { root, path, config } = require("./common.cjs");
config();
const { AgentProjectState } = require(
  path.join(
    root,
    "functions/node_modules/firebase-tools/lib/emulator/auth/state.js",
  ),
);
const create = AgentProjectState.prototype.createVerificationCode;
AgentProjectState.prototype.createVerificationCode = function (phone) {
  const v = create.call(this, phone);
  if (["+15555550101", "+15555550102", "+15555550103"].includes(phone))
    v.code = "123456";
  return v;
};
process.argv[1] = path.join(
  root,
  "functions/node_modules/firebase-tools/lib/bin/firebase.js",
);
require(process.argv[1]);
