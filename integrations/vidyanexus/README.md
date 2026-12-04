# VidyaNexus integration — B1

The Data Connect StudentTransport patch and prior merge instructions are **retired** and retained only under `archive/` as historical evidence. Both installer entrypoints fail closed. Do not merge or deploy archived connectors.

The accepted integration is a scoped ERP HTTP API, durable ERP outbox and transport-only Firebase identity bridge, with separate apps first. See [ERP contract](../../docs/ERP_CONTRACT.md), [OpenAPI](../../docs/erp.openapi.json) and [B1 report](../../docs/B1_REPORT.md).

`strict-rules/` remains the namespaced-claims rules variant; `relationship-checks.mjs` and `claims/` remain historical helper tests, not a Neon authorization implementation. The current identity bridge is in `functions/src/erp/bridge.ts`. No ERP files are changed by B1.
