# Kubernetes Observability Golden Path

## Table of Contents

- **Overview:** [Purpose](#purpose), [Architecture](#architecture), [What It Installs](#what-it-installs)
- **Get started:** [Requirements](#requirements), [Quick Start](#quick-start), [Demo and Tests](#demo-and-tests), [Cleanup](#cleanup)
- **Dashboards and alerts:** [Dashboards](#dashboards), [Alerts](#alerts)
- **Configuration:** [Configuration Variables](#configuration-variables), [Make Targets](#make-targets), [Storage](#storage), [Production Configuration](#production-configuration), [Upgrade Procedure](#upgrade-procedure)
- **Limits and help:** [What This Baseline Guarantees](#what-this-baseline-guarantees), [Scope and Non-goals](#scope-and-non-goals), [Limitations](#limitations), [Troubleshooting](#troubleshooting), [Security](#security), [Version Pins](#version-pins)

## Purpose

This project provides an opinionated Kubernetes observability baseline that can be installed on a cluster using Helmfile and Make.

"Golden path" here means a reference pattern: a curated, integrated, reproducible starting point that a platform team can adopt and maintain. It is not a certified standard and does not claim organizational endorsement on its own. The value is not broader metric coverage than the upstream charts, which ship many more dashboards. The value is that metrics, logs, Kubernetes Events, alerts, runbooks, storage configuration, and validation are versioned and installed together as one baseline.

The goal is not to provide every possible metric or dashboard. It provides a small, consistent set of operational dashboards covering:

- cluster health
- workload health
- capacity and saturation
- logs and Kubernetes Events
- health of the observability stack itself

The dashboards, alerts, recording rules, log pipeline, storage configuration, demo workloads, and validation scripts are maintained together as one installable baseline.

## Architecture

See [Architecture](docs/architecture.md) for the component diagram and release ordering.

![Kubernetes observability architecture](docs/assets/architecture.png)

## What It Installs

Five Helm releases:

- prometheus-operator-crds: ServiceMonitor and PrometheusRule CRDs, so the Loki and Fluent Bit charts can create ServiceMonitors that the VictoriaMetrics operator converts
- victoria-metrics-k8s-stack: VictoriaMetrics operator, vmsingle (kind/local) or vmcluster (production), vmagent, vmalert, Alertmanager, Grafana, kube-state-metrics, node-exporter, and the default kube-prometheus rule groups
- Loki
- `fluent-bit`: container logs, DaemonSet with one pod per node
- `fluent-bit-events`: Kubernetes Events, Deployment with one replica so that each Event is collected once

Installed by the scripts and Make targets:

- Git-provisioned Grafana folder `Golden Path` with exactly five dashboards
- Repository-owned recording rules and gap-filling alerts as VMRules
- Demo workload and live validators

## Requirements

- Kubernetes cluster with a default StorageClass, or set `STORAGE_CLASS`
- `kind` for the Quick Start cluster
- `kubectl`, `helm`, `helmfile`, `python3`, `jq`, `promtool`, `ruby`
- `shellcheck` for optional shell linting

`promtool` and `ruby` are used by `make validate` (rule syntax checks and YAML parsing).

Cloud-provider, managed Kubernetes, cloud load-balancer, and cloud CSI metrics are not required. Installation requires outbound internet access: Helm charts are pulled from their repositories and the stack sync-job downloads the default kube-prometheus rule groups from upstream GitHub.

## Quick Start

```bash
kind create cluster --name golden-path
make doctor
make install PROFILE=kind
make validate
make demo-up
make test
make grafana
```

Use `PROFILE=local` for Minikube, Docker Desktop, k3d, or a small development cluster with a working default StorageClass.

The `kind` profile is the primary development and validation environment and needs no cloud provider. Kind nodes run as containers. Resource usage, storage, network, and saturation values should therefore be treated as demonstration data rather than production-capacity measurements. In the kind profile, etcd, kube-scheduler, and kube-controller-manager scraping is disabled because those components bind to 127.0.0.1 inside Kind nodes.

## Demo and Tests

```bash
make demo-up
make demo-failures
make demo-reset
make demo-down
make test
```

Failure fixtures are isolated in `golden-path-demo` and do not use absurd CPU or memory requests. `make test` supports the kind and local profiles.

## Cleanup

```bash
make demo-down
make uninstall
kind delete cluster --name golden-path
```

## Dashboards

After installation, Grafana contains a folder named `Golden Path` with exactly five dashboards. They are committed to Git and provisioned automatically, so no manual import is required.

- Cluster Health
- Workload Health
- Capacity & Saturation
- Logs & Events
- Observability Stack Health

The dashboards primarily use metrics exposed by:

- kube-state-metrics
- kubelet and cAdvisor
- node-exporter
- Kubernetes control-plane components
- VictoriaMetrics (vmsingle/vmcluster, vmagent, vmalert)
- Alertmanager
- Loki
- Fluent Bit

Metric queries are PromQL-compatible and served by VictoriaMetrics through a Grafana datasource with uid `prometheus`. Queries do not assume raw Kubernetes metrics have a `cluster` label. Loki queries use Fluent Bit labels: `cluster`, `environment`, `namespace`, `workload`, `container`, `source`, `reason`, and `type`.

The screenshots below were taken on a three-node Kind cluster with the demo workload and the controlled failure fixtures installed.

### Cluster Health

![Cluster Health dashboard](docs/assets/dashboard-cluster-health.png)

### Workload Health

![Workload Health dashboard](docs/assets/dashboard-workload-health.png)

### Capacity & Saturation

![Capacity and Saturation dashboard](docs/assets/dashboard-capacity-saturation.png)

### Logs & Events

![Logs and Events dashboard](docs/assets/dashboard-logs-events.png)

### Observability Stack Health

![Observability Stack Health dashboard](docs/assets/dashboard-observability-stack-health.png)

See [Dashboard documentation](docs/dashboards.md) for dashboard purpose, metrics, variables, and expected behavior.

## Alerts

The default kube-prometheus rule groups ship with victoria-metrics-k8s-stack and are evaluated by vmalert. This repository adds only gap-filling alerts for Fluent Bit drops/retries, Loki discards/ingestion failures, and PVC pressure. Every custom alert has a runbook under `runbooks/`.

### Alert routing and notifications

Routing decides which alerts reach which receiver. The pattern is in `environments/production/alertmanager-receiver.example.yaml`:

- The top-level route uses the `"null"` receiver as the default. Alerts opt in through child routes; anything that matches no route is dropped rather than notified.
- Child routes match on labels such as `severity`, `namespace`, and `alertname`. Matchers support `=`, `!=`, `=~` (regex), and `!~`.
- Alertmanager evaluates child routes top to bottom and stops at the first match. `continue: true` lets a matched alert also fall through to later sibling routes, so more specific email routes must come before a broad Slack catch-all.
- `group_by` with `group_wait`/`group_interval` controls batching, so related alerts arrive as one notification instead of many.

The example routes `severity="critical"` and a named set of warnings to an email receiver, and all critical/warning alerts to Slack. Start with critical-only email and add specific warnings by `alertname` as you learn which are actionable.

## Configuration Variables

`PROFILE`, `NAMESPACE`, `CLUSTER_NAME`, `ENVIRONMENT`, `STORAGE_CLASS`, `VM_STORAGE_SIZE`, `VM_RETENTION`, `LOKI_STORAGE_SIZE`, `LOKI_RETENTION`, `GRAFANA_STORAGE_SIZE`, `ALERTMANAGER_STORAGE_SIZE`, `GRAFANA_URL`.

`NAMESPACE` defaults to `observability`. If `CLUSTER_NAME` is unset, it is derived from the current Kubernetes context and sanitized for labels. `ENVIRONMENT` is independent from `CLUSTER_NAME`. `cluster` and `environment` are attached to all scraped metrics as vmagent external labels and to rule outputs by vmalert.

| Variable | Default | Purpose |
| --- | --- | --- |
| `GRAFANA_URL` | `http://localhost:3000` | Base URL for `dashboard_url` in alert annotations |

## Make Targets

Run `make help` for the target list. Write targets print the Kubernetes context and refuse production writes unless `CONFIRM_PRODUCTION=yes`. `make metrics` port-forwards the VictoriaMetrics query API (vmsingle on kind/local, vmselect on production).

## Storage

- VictoriaMetrics kind/local use vmsingle with a PVC (`VM_STORAGE_SIZE`, `VM_RETENTION`).
- VictoriaMetrics production uses vmcluster with PVC-backed vmstorage replicas.
- Loki kind/local use SingleBinary mode with filesystem PVC.
- Loki production uses object storage and Distributed microservices.
- Grafana uses one replica. Persistence is enabled in production and dashboards remain Git-provisioned.
- Alertmanager uses persistent storage in production so silences and notification state survive restarts.
- `make uninstall` keeps PVCs. `make purge CONFIRM_PURGE=yes` deletes PVC data.

## Production Configuration

`PROFILE=production` is a reference profile, not a universal production promise. It uses VictoriaMetrics cluster mode (vmstorage x3, vmselect x2, vminsert x2, replication factor 2), persistent Alertmanager with two replicas, single-replica Grafana with a PVC-backed SQLite database, and Loki `Distributed` mode with object storage.

Minimum practical production shape: at least 3 worker nodes, a working default or selected StorageClass, object storage for Loki, and enough capacity for the requests in `environments/production/`.

Required production inputs:

```bash
export LOKI_OBJECT_STORE_BUCKET=<bucket>
export LOKI_OBJECT_STORE_REGION=<region>
export LOKI_OBJECT_STORE_ENDPOINT=<optional-endpoint>
make install PROFILE=production CONFIRM_PRODUCTION=yes
```

Do not commit object-store credentials. Use workload identity, an existing Secret, or an external secret controller.

By default the production profile installs Alertmanager with the `"null"` receiver, so no notifications are sent. To wire notifications, copy `environments/production/alertmanager-receiver.example.yaml` to `environments/production/alertmanager-receiver.yaml` and set real receivers. The helmfile loads that file only when it exists, and the copied file is gitignored so webhooks and credentials stay out of Git. See [Alert routing and notifications](#alert-routing-and-notifications) for how the routing tree selects which alerts reach which receiver.

Do not inline SMTP passwords or webhook URLs. Mount a Secret into Alertmanager by listing its name under `alertmanager.spec.secrets` and reference the mounted key with `smtp_auth_password_file` (or `api_url_file` for Slack).

## Upgrade Procedure

Update `versions.yaml`, review official chart values, run:

```bash
make validate
make template PROFILE=kind
make template PROFILE=local
```

Then install on a disposable cluster and run `make demo-up && make test`.

## What This Baseline Guarantees

For the supported profiles, the repository validates that:

- dashboard JSON is structurally valid
- dashboard layouts do not contain missing or overlapping panels
- expected VictoriaMetrics and Loki datasources are configured
- required workloads become ready
- scrape targets are available
- Loki receives container logs and Kubernetes Events
- repository-owned recording rules and alerts are loaded

It does not guarantee that every panel contains data at all times. Some panels require a matching workload, generated traffic, an active alert, or a deliberately triggered demo failure.

## Scope and Non-goals

This is cluster observability. It does not provide application request rate, latency, or error rate unless applications, ingress controllers, or service meshes expose those metrics. It does not install Tempo, OpenTelemetry Collector, VictoriaLogs, VictoriaTraces, service mesh dashboards, or business metrics.

There are no load balancer or L7 request metrics, by design. Kind has no cloud load balancer to scrape. Cloud load balancer metrics (AWS ELB/ALB, GCP, Azure) live in the provider's monitoring API, not on a Prometheus-style `/metrics` endpoint, so they require a dedicated exporter. L7 request metrics come from an ingress controller or service mesh, none of which this baseline installs. To add them: install an ingress controller or mesh that exposes a ServiceMonitor, or run a cloud metrics exporter in production.

## Limitations

* The `production` profile is not ready to use as it is. See [Before You Use It in Production](docs/production.md#before-you-use-it-in-production).

## Troubleshooting

- Storage failures: run `make doctor` and confirm the default or selected StorageClass.
- Empty dashboards: run `make demo-up`, wait two minutes, then `make test`.
- Grafana password: run `make credentials`.
- Missing default rules: check the victoria-metrics-k8s-stack sync-job logs; it needs outbound access to GitHub.
- Loki production failures: verify object-store bucket, region, endpoint, and workload identity or Secret wiring.

## Security

No credentials belong in Git. The static validator scans tracked files for common secret-looking assignments, but that is a guardrail, not a replacement for review.

## Version Pins

Pins live in `versions.yaml`. Chart repositories are the official prometheus-community, victoriametrics, grafana, and fluent Helm repositories.
