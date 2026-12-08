const net = require("node:net");
const { ports } = require("./common.cjs");
function probe(port) {
  return new Promise((resolve) => {
    const socket = net.createConnection({ host: "127.0.0.1", port });
    const done = (value) => {
      socket.destroy();
      resolve(value);
    };
    socket.setTimeout(1000, () => done("down"));
    socket.once("connect", () => done("up"));
    socket.once("error", () => done("down"));
  });
}
async function health() {
  return Object.fromEntries(
    await Promise.all(
      Object.entries(ports)
        .filter(([name]) => name !== "control")
        .map(async ([name, port]) => [name, { port, tcp: await probe(port) }]),
    ),
  );
}
module.exports = { health, probe };
