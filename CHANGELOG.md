# Changelog

## 0.6.0+6 — unreleased M6 candidate (2 December 2026)

- Add merge/cutover kit, reusable ERP contract checks, historical-trip migration rehearsal and rollback.
- Preserve VidyaNexus roles with namespaced transport claims; retain legacy StopIQ token compatibility.
- Enforce App Check on non-emulator callables and activate device attestation in app/background tracking.
- Require sequenced atomic telemetry; reject sequence aliases and revoked-driver access.
- Add scoped system health, structured ID-only logs, per-tenant send leases and new-trip kill switch.
- Bound notification position-history reads and replace contended notification audit locks with optimistic updates.
- Add load/failure tooling, dependency audit evidence, cost model, monitoring, release and pilot documentation.
- Remove Android release debug-signing fallback; add explicit dev/staging/prod compile configurations.

M1–M5 accepted; historical implementation and verification remain in docs/M1_REPORT.md through docs/M5_REPORT.md. This candidate has not been deployed, signed for stores, or approved for a real pilot.
