(async () => {
  const { config, path, ports } = require("./common.cjs"),
    c = config();
  const { pathToFileURL } = require("node:url");
  const { createServer } = await import(
    pathToFileURL(path.join(c.erp, "web/node_modules/vite/dist/node/index.js"))
  );
  const react = (
    await import(
      pathToFileURL(
        path.join(
          c.erp,
          "web/node_modules/@vitejs/plugin-react/dist/index.mjs",
        ),
      )
    )
  ).default;
  const server = await createServer({
    root: path.join(c.erp, "web"),
    configFile: false,
    envFile: false,
    cacheDir: path.join(c.directory, "vite-cache"),
    plugins: [
      {
        name: "b4-offline-styles",
        enforce: "pre",
        transform(code, id) {
          if (id.endsWith(".css"))
            return require("./offline-css.cjs").offlineCss(code);
        },
      },
      react(),
    ],
    define: {
      "import.meta.env.VITE_NEON_API_BASE_URL": JSON.stringify(
        `http://${c.clientHost}:${ports.erp}`,
      ),
      "import.meta.env.VITE_STOPIQ_ACCESS_ENABLED": '"true"',
    },
    server: {
      host: c.bind,
      port: ports.web,
      strictPort: true,
      headers: {
        "Content-Security-Policy": `default-src 'self'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self' data:; connect-src 'self' http://${c.clientHost}:4100 ws://${c.clientHost}:5173; frame-src 'none'; object-src 'none'`,
      },
      fs: { allow: [c.erp] },
    },
    optimizeDeps: {
      noDiscovery: true,
      include: [
        "react",
        "react-dom",
        "react-dom/client",
        "react/jsx-runtime",
        "react/jsx-dev-runtime",
        "react-router",
        "react-router-dom",
        "cookie",
        "set-cookie-parser",
      ],
      exclude: ["lucide-react"],
    },
    resolve: {
      dedupe: ["react", "react-dom", "react-router", "react-router-dom"],
    },
  });
  await server.listen();
  console.log("ERP admin web ready");
  process.on("SIGTERM", () => server.close().then(() => process.exit()));
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
