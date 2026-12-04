# Monitoring and alert setup — not deployed

Owner: Firebase/SRE lead. Create a **staging** dashboard first; test alert delivery with synthetic incidents before considering production. IDs may be logged, but not child/guardian names, phone/email, photos, token values, coordinates, notification bodies or ERP payloads. Restrict log/dead-letter access and retention. M6 sanitizes ERP failures to a fixed reason plus dead-letter ID; notification events/delivery results include tenantId, branchId, tripId and eventKey. Telemetry logs every twentieth processed sequence with counts/duration, not coordinates. Do not enable verbose SDK payload logging in release builds.

## Dashboard and alerts

In Cloud Monitoring → Metrics Explorer select the explicit staging project, create each chart below, then Save chart to dashboard **StopIQ transport operations**. Configure email/on-call channels owned by the school operations lead and SRE, and create alert policies with the stated window. Add environment/project filters to every policy. No channel was contacted or provisioned here.

| Signal / chart | Source and aggregation | Alert / owner |
|---|---|---|
| Notification failures | Logs filter `jsonPayload.message="notification_delivery"`; create distribution/counter metrics extracting numeric `failed` and `accepted`; ratio sum(failed)/(sum(failed)+sum(accepted)), dry-run excluded | >5% over 5 min with ≥20 attempted devices; any SOS failed/dead letter is urgent / SRE + transport lead |
| Delivery backlog count/age | `pubsub.googleapis.com/subscription/num_undelivered_messages` and `pubsub.googleapis.com/subscription/oldest_unacked_message_age`, filter actual subscription serving `stopiq-notifications` | oldest >60 s warning, >180 s critical for 2 min; backlog rising >5 min / SRE |
| Function errors/latency | 2nd-gen underlying Cloud Run service `run.googleapis.com/request_count` by response_code_class; `run.googleapis.com/request_latencies` p50/p95 | 5xx >1% with ≥50 requests/5 min, p95 >2 s/5 min for telemetry; isolate report/sync long jobs / SRE |
| Stale active trips | Admin system-health endpoint `staleTrips` plus driver_stale domain-event logs and fleet status | any active pilot bus >60 s investigate; >180 s call driver/office using safe procedure / transport lead |
| ERP sync | `jsonPayload.message="erp_sync_failed"`; last successful sync from health | any failure unresolved 5 min; no success within expected source-event/reconciliation interval / ERP lead |
| Scheduled job failures | Cloud Scheduler execution logs, resource `cloud_scheduler_job`, failed/timeout attempts; chart last successful notificationMaintenance, reconcileErpNightly and operations nightly job | one exhausted job or missed daily reconciliation by 04:00 local / SRE |
| RTDB connections | `firebasedatabase.googleapis.com/network/active_connections` | >2× measured baseline for 5 min; pilot >100 connections unexpected / SRE |
| RTDB write/load spikes | `firebasedatabase.googleapis.com/io/database_load`, grouped by operation type; sent payload bytes and HTTPS request count | load >0.6 for 5 min; write/connection rate >2× rehearsal baseline / SRE |
| Costs | Billing budget actual and forecast, scoped project + service | 50/80/100% actual and 100% forecast; owner receives all levels / budget owner |

Metric/resource labels vary by deployed function generation and RTDB instance. Verify the real descriptor in Metrics Explorer and pin the deployed subscription/service names; do not apply a template to an empty metric and call it monitored. Sources: [Cloud Run monitoring](https://docs.cloud.google.com/run/docs/monitoring), [RTDB monitoring](https://firebase.google.com/docs/database/usage/monitor-performance), [RTDB usage metrics](https://firebase.google.com/docs/database/usage/monitor-usage).

The admin System health screen is branch/role scoped, reads at most 501 pending delivery rows, 501 recent event rows and 101 active trips, and labels capped results. It shows last successful sync, oldest queued age, failed sends (24h), and stale trips. Counts beyond caps are lower bounds. It is a diagnostic view, not a replacement for project-wide Pub/Sub metrics. Old delivery records need tenant/branch backfill or drainage before cutover. Test that a parent/driver/other branch cannot invoke it.

## Budget controls and response

Start with the model in LOAD_REHEARSAL.md, replace rates with actual regional SKUs, and include ERP SQL, Maps, OTP, Storage, logs and backups. Set a separate small staging budget. Alert-only budgets do not guarantee a cap for all Firebase services; newer spend-cap features apply only to supported services. Verify applicability with the billing owner rather than assuming a universal cutoff. [Cloud Billing budget guidance](https://docs.cloud.google.com/billing/docs/how-to/budgets).

Source-level controls: maxInstances=20/concurrency=40 per function; telemetry cadence/rules; bounded health/fleet queries; 10 MiB uploads; report ≤32 days/5,000 facts; notification broadcast rate limits; tenant live-send lease ≤24h; and a tenant new-trip switch. Configure supported API quotas (especially Maps and SMS/OTP), organization billing controls and deployment limits in staging. Function instance caps bound concurrency, **not total monthly spend**. Do not auto-disable billing on a shared ERP project: that can disable safety operations and ERP. At a critical budget alert, the on-call owner disables new transport trips/live-send leases, preserves active tracking until safe handoff, reviews traffic, and uses the school fallback process. Only the billing owner may authorize broader service suspension.

## Recovery

For backlog: inspect IDs/status/error codes, verify Pub/Sub subscriber and FCM health, restore known transient failures with existing backoff. Never bulk replay ambiguous sends. For stale GPS: check timestamps, permissions and driver safety; never fabricate a heartbeat. For ERP outage: cached snapshots remain available; do not clear them. For a sync lease: wait for expiry or verify no owner is running before manual repair. For alert drills, capture channel receipt time and acknowledgement/closure in GO_NO_GO.md; none are marked passed merely because a policy is documented.
