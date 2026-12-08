// Demo child processes can make outbound TCP connections ONLY to local services.
const net = require("node:net"),
  original = net.Socket.prototype.connect;
net.Socket.prototype.connect = function (...args) {
  const o = Array.isArray(args[0]) ? args[0][0] : net._normalizeArgs(args)[0];
  if (
    !o.path &&
    !["localhost", "127.0.0.1", "::1", "[::1]"].includes(o.host ?? "localhost")
  )
    throw Error("B4 blocked non-loopback outbound connection");
  return original.apply(this, args);
};
// No real environment files. Synthetic settings are inherited explicitly.
const fs = require("node:fs"),
  read = fs.readFileSync;
fs.readFileSync = function (file, ...args) {
  if (
    typeof file === "string" &&
    (/(?:^|[/\\])\.env(?:\.[^/\\]+)?$/.test(file) ||
      file.includes("application_default_credentials.json"))
  )
    throw Error("B4 does not read environment files");
  return read.call(this, file, ...args);
};

// Block metadata/DNS probes before any resolver traffic as well.
const dns = require("node:dns");
const lookup = dns.lookup;
dns.lookup = function (host, ...args) {
  if (host && host !== "localhost" && !net.isIP(host)) {
    const callback = args.at(-1);
    const error = Object.assign(new Error("B4 blocked non-loopback DNS"), {
      code: "ENOTFOUND",
    });
    if (typeof callback === "function") {
      queueMicrotask(() => callback(error));
      return;
    }
    throw error;
  }
  return lookup.call(this, host, ...args);
};
