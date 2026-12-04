# M6 VidyaNexus merge guide

This package is additive. The host repository/schema is absent here, so it is **mergeable source with explicit host mapping steps**, not a claim that the real connector has compiled. No command below was run against a real project. Do not deploy to production as part of M6.

## Exact paths and preparation

From the StopIQ root, replacing only the host path:

```sh
node integrations/vidyanexus/install.mjs --target /path/to/VidyaNexus
# Inspect the ten proposed destination paths; then prepare a local host checkout:
node integrations/vidyanexus/install.mjs --target /path/to/VidyaNexus --apply
```

The installer refuses to overwrite differing files. Destinations:

| StopIQ source | VidyaNexus destination |
|---|---|
| dataconnect/schema/student_transport.gql | dataconnect/schema/stopiq_student_transport.gql |
| dataconnect/transport-connector/{connector.yaml,queries.gql,mutations.gql} | dataconnect/stopiq-transport/{connector.yaml,queries.gql,mutations.gql} |
| erp-query-templates/required-reads.gql.template | dataconnect/stopiq-transport/required-reads.gql.template |
| m5-operations/operations.gql.template | dataconnect/stopiq-transport/operations.gql.template |
| claims/transport-claims.ts | functions/src/integrations/stopiq/transport-claims.ts |
| strict-rules/{firestore.rules,database.rules.json,storage.rules} | firebase/stopiq-transport/{firestore.rules,database.rules.json,storage.rules} |

1. Include the additive schema/connector in the existing `dataconnect/dataconnect.yaml` service. Preserve the current service ID, region, SQL database and every ERP table. Adapt string ID scalars only where the real master uses a different scalar; do not invent duplicate master tables.
2. Map Student, StudentGuardian, Branch, Class and Staff table/field names in the two `.template` files. Preserve operation names, response aliases and tenant/branch filters. Rename to `required-reads.gql` and `operations.gql` **only after mapping**. Bind branch revision to the existing ERP outbox/change watermark.
3. Public queries use `auth.token.transport.{tenantId,branchId,role}`. Direct client mutations are `NO_ACCESS`; only the privileged batch gateway writes StudentTransport. The older single-row mutation is quarantined, not used by the runtime. The host must enforce student/branch/year existence and current membership **in the same ERP transaction** as the batch upsert. Use the actual host schema's checks/FKs; portable strings cannot establish unknown ERP foreign keys. `relationship-checks.mjs` validates a reviewed export, and the runtime gateway rechecks active students/current year before mutation, but neither substitutes for atomic host constraints.
4. Keep existing role guards unchanged. Call `grantTransportAccess` only from the current trusted identity service after its existing administrator guard and authoritative staff/guardian relationship lookup. The helper adds `transport` and preserves top-level `role`, `tenantId`, permissions, etc. Serialize claim updates per UID in the host; Firebase Auth does not provide compare-and-set. Refresh the signed-in token after a grant. Use the StopIQ deactivation/privacy hooks for immediate cached-token denial, then strip only transport claims. Do not blindly re-enable access/suppression markers on ordinary ERP sync.
5. Test that the same UID remains authorized for its previous ERP actions, acquires only its approved transport scope, and loses only transport access on revocation. `guardianOf` is an optional hint, not an access-control source. Omit it if the total custom-claim JSON would exceed 1,000 bytes.
6. Register approved scopes at `transport/erpSyncScopes/{tenantId}_{branchId}`. Publish `vidyanexus-erp-changes` only after successful ERP commits using the existing outbox; IAM admits only the ERP publisher. Set `STOPIQ_ERP_SERVICE`, `STOPIQ_ERP_LOCATION`, `STOPIQ_ERP_CONNECTOR`; enable readiness flags only after the following checks.

## Commands in the host's local staging checkout

Use the host's pinned Firebase CLI and explicit staging project. These prepare/inspect; no production command is provided:

```sh
firebase dataconnect:sql:diff --project YOUR_STAGING_PROJECT
firebase dataconnect:sdk:generate --project YOUR_STAGING_PROJECT
firebase emulators:start --only dataconnect --project YOUR_STAGING_PROJECT
```

Inspect SQL diff: only StudentTransport/its indexes/approved constraints may change. A local emulator compiler must accept all operations. Never apply a SQL diff that changes unrelated ERP masters. Host schema application/deployment requires a separately reviewed staging procedure.

## Gateway contract parity

`functions/src/erp/contract.ts` exports `verifyErpContract(gateway, scope, expected)` against the shared ErpGateway interface. It checks schema/scope, complete ordered exclusive pagination, unique IDs, class references, current academic year and exact guardian relationships against a trusted synthetic fixture. It rejects missing/orphan/foreign responses. Tests exercise the emulator implementation and the Data Connect response adapter with the same contract; this does not certify the real connector.

Once synthetic fixture data is bound to the **real staging** connector, copy `contract.example.json` to a private file and list every expected student/guardian per branch. Include at least 205 students, inactive records, unassigned students, multiple guardians, two tenants and branches, and an empty branch. Run:

```sh
cd /path/to/StopIQ/functions
npm run build
GCLOUD_PROJECT=YOUR_PROJECT-staging STOPIQ_ERP_CONNECTOR_READY=true \
STOPIQ_ERP_SERVICE=YOUR_SERVICE STOPIQ_ERP_LOCATION=YOUR_REGION \
STOPIQ_ERP_CONNECTOR=stopiq-transport npm run test:gateway -- /private/tmp/erp-contract.json
```

Use a least-privilege staging service account through ADC; do not commit credentials. Run authenticated connector negative tests separately: parent/driver/anonymous writes; cross-tenant admin lookup; a student moved during batch assignment; wrong year/stop; duplicate composite key; failed batch rollback; repeated identical assignment. Run `relationship-checks.mjs` against the exported synthetic fixture before and after migration. Capture results in `docs/GO_NO_GO.md`.

Host mounting keeps Riverpod/go_router and the existing auth stream. Supply the module's TenantAuthAdapter from host ID tokens. Build the host with explicit `APP_ENV=staging` or `prod`, the matching Firebase project/options and App Check activation. Default `dev` intentionally selects demo emulators. The module's tracking service activates App Check when it restarts outside emulator mode.

Namespaced revocation leaves an empty `transport:{}` tombstone so an existing ERP role named driver/parent cannot regain access through legacy fallback. All top-level host fields remain unchanged. Flat legacy StopIQ-only identities still have their transport-owned root fields removed.

## Mandatory strict-claim cutover for a shared ERP

The standalone app temporarily accepts flat legacy StopIQ claims. A host ERP might already have roles named parent/driver; **do not enable that fallback in a shared host deployment**. After granting namespaced claims to every approved pilot identity, set `STOPIQ_REQUIRE_NAMESPACED_CLAIMS=true` for Functions and use `strict-rules/{firestore.rules,database.rules.json,storage.rules}` for the StopIQ named database/RTDB/document paths. These generated variants remove root-claim fallback, so a host role alone cannot grant transport access. Merge Storage/RTDB paths with existing host rules rather than replace unrelated ERP rules; the named Firestore database is independent.

Regenerate after any rule change with `python3 tools/release/strict_claim_rules.py`. `firebase.strict-emulators.json` runs the strict variants against the namespaced readiness cases. Host identity middleware should reject missing transport namespaces before mounting the module. Test old/empty/null namespaces and cached revoked tokens. Do not remove compatibility in the standalone default rules until its old clients have migrated; this is an explicit staged cutover step, not an automatic production edit.
