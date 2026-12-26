# Production Reference

The production profile enables VictoriaMetrics cluster mode (`vmstorage` x3 with persistent volumes, `vmselect` x2, `vminsert` x2, replication factor 2), two vmagent replicas, persistent Alertmanager with two replicas, persistent Grafana, production-sized resource requests, and Loki Distributed mode backed by object storage.

Required object storage variables:

```bash
export LOKI_OBJECT_STORE_BUCKET=<bucket>
export LOKI_OBJECT_STORE_REGION=<region>
```

Use workload identity or a Secret managed outside Git for credentials.

## Before You Use It in Production

This profile is a starting point. It is rendered by `make validate`, but it has not been tested on a production cluster.

| Area | Current state | What to add |
| --- | --- | --- |
| Testing | `make test` supports only the `kind` and `local` profiles | Install it on a staging cluster and check metrics, logs, Events, and alerts |
| Alerts | The `"null"` receiver drops all notifications | Slack, email, or PagerDuty, see [Alert routing](../README.md#alert-routing-and-notifications) |
| Grafana access | No Ingress, TLS, or SSO | Ingress with TLS, and SSO through your identity provider |
| Grafana database | SQLite, one replica | An external PostgreSQL or MySQL database, if you need more than one replica |
| Loki access | `auth_enabled: false`, no NetworkPolicy | A NetworkPolicy that allows only Fluent Bit, Grafana, and vmagent |
| Scheduling | No anti-affinity rules for `vmstorage` | Anti-affinity or topology spread across nodes and zones |
| vmalert | One replica | A second replica with alert deduplication, as described in the VictoriaMetrics documentation |
| Backups | No VictoriaMetrics backup | `vmbackup` to object storage, and a tested restore |
| Installation | Default rules are downloaded from GitHub during installation | A mirror or vendored rules, if the cluster has no internet access |
| Sizing | Example requests, storage, and 15-day retention | Values based on your number of nodes, active series, and log volume |
