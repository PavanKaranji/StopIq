# StopIQ / VidyaNexus workspace rules

- Sibling repositories are `../StopIq` and `../VidyaNexusTheApp`. Work on `stopiq-integration` in both for this integration; verify both branches before edits.
- `StopIq/docs/ERP_CONTRACT.md` and `StopIq/docs/erp.openapi.json` are the integration contract source of truth. A contract change requires corresponding implementation and tests in both repositories plus the cross-repository contract check.
- Feature flags default OFF. Enable them only in an explicitly authorized local rehearsal. Preserve existing ERP roles/auth guards and Firebase authorization rules.
- Never connect to Neon, any cloud project, production data or a real DATABASE_URL. No deployment, real credentials, real pushes, or downloads. Use installed Node 22, local PostgreSQL, `demo-stopiq` Firebase emulators and synthetic fixtures with throwaway test keys only.
- Do not read secret environment files to discover credentials. Local test scripts must validate loopback database/emulator targets and refuse unsafe configuration.
- Preserve unrelated changes. Report tests actually run, failures, skips and unverified native/device behavior honestly; screenshots are evidence only of the state shown.
- Run `../StopIq/scripts/check-all` for the integrated checks once available. Do not download missing tools or dependencies.
