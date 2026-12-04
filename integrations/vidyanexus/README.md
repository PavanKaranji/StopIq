# VidyaNexus transport merge kit — M6

Start with [MERGE_GUIDE.md](MERGE_GUIDE.md). It lists the exact host destination paths, dry-run installer, schema/connector mapping, relationship checks, namespaced claim extension, parity tests and required host authorization checks.

This additive package does not change ERP master tables. `StudentTransport` retains the agreed eight fields. Public reads are scoped to the namespaced transport administrator. Link writes are server-only and must pass the existing host guards plus atomic relationship validation. `.template` files deliberately require mapping to the absent host schema before compilation.

The mock gateway and Data Connect response adapter share the same executable contract suite; the real VidyaNexus connector, publisher/IAM, SQL diff and claim writer are **not verified here**. Local source installation is not deployment authorization. Production migration/cutover and backup ownership are in [CUTOVER.md](../../docs/CUTOVER.md); all unresolved gates remain in [GO_NO_GO.md](../../docs/GO_NO_GO.md).
