# M5 VidyaNexus operations patch

No ERP master table changes are included. Merge the M2 StudentTransport table first, then adapt `operations.gql.template` into the existing transport connector. Map only Staff table/field names and ID scalar types to your host schema. The StudentTransport mutation uses the existing eight fields and stable tenant/branch/student/academic-year composite key.

Required operations:

- `StopIQGetStaff(tenantId, branchId, afterStaffId, limit)` returns `{items:[{staffId,uid,displayName,phone}]}` ordered by staffId; 50 rows maximum. UID is the already-provisioned Firebase Auth UID, not the ERP staff database ID. Only active staff in the requested branch are selected. The adapter derives the next cursor from the final item.
- `StopIQAssignStudentTransportBatch(links)` receives at most 100 rows containing tenantId, branchId, studentId, routeId, pickupStopId, dropStopId, academicYearId and status. The allowlist excludes every other field. Upsert all links atomically; replaying identical composite keys replaces the same links. StopIQ keeps the command fingerprint/lock in its own database. No extra ERP command table is required.

Both operations are `@auth(level: NO_ACCESS)`: clients cannot invoke them directly. The privileged Functions Admin SDK executes them only after canonical transport_admin claims and branch checks. Scope is derived from claims, never accepted from client payloads. Keep IAM access to the connector restricted to the intended Functions service account. The existing client-facing M2 operations retain their explicit role/claim guards.

Compile this template with the real host schema; test cross-tenant/branch access, conflicting academic years, transaction rollback and replay. Retain the M2 ERP-change publishing/snapshot revision contract. StopIQ immediately reconciles the branch after assignment; failed reconciliation keeps the branch operation lock so another trip cannot start with a partially updated snapshot. Retry the same command ID and payload.

Configure STOPIQ_ERP_OPERATIONS_READY=true only after those host tests pass, together with STOPIQ_ERP_CONNECTOR_READY, STOPIQ_ERP_SERVICE, STOPIQ_ERP_LOCATION and STOPIQ_ERP_CONNECTOR. The adapter fails closed until then. Staff records need provisioned Auth users; phone onboarding is available independently. No host compilation, cutover, migration or production write has been performed here.

References: [Admin SDK execution privileges](https://firebase.google.com/docs/reference/admin/node/firebase-admin.data-connect.dataconnect), [bulk Admin SDK operations](https://firebase.google.com/docs/sql-connect/admin-sdk). The repository contract checker validates GraphQL syntax/operation shape, not host schema or IAM.
