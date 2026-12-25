# Kubernetes Examples

Small Kubernetes examples for learning and validating practical platform engineering patterns.

This repository is provided as-is for learning and experimentation, without warranty of any kind. The examples are not fully tested for production use. You are responsible for reviewing, adapting, and validating them before use, and the author is not liable for misuse, damage, data loss, security issues, or other consequences resulting from this material.

## Examples

* [SLO Demo](./k8s-slo-demo/README.md) — A demonstration of Service Level Objectives (SLOs) and error budgets using a Flask application, Prometheus, and Grafana.
* [Gatekeeper Policies](./k8s-gatekeeper-policies/README.md) — OPA Gatekeeper ConstraintTemplates and Constraints for enforcing cluster-wide rules, with good and bad example manifests.
* [Namespace Onboarding](./k8s-namespace-onboarding/README.md) — A small generator that turns one team YAML into namespace-scoped manifests: RBAC, quotas, limits, and NetworkPolicy.
* [Observability Golden Path](./k8s-observability-golden-path/README.md) — A Helmfile baseline for VictoriaMetrics, Grafana, Loki, Fluent Bit, dashboards, alerts, and runbooks.
* [GitHub ARC Runners](./k8s-github-arc-runners/README.md) — Work-in-progress Kind lab for repository-level runner scale sets, native scaling, ARC metrics, and Grafana.
* [Karpenter on EKS](./k8s-karpenter/README.md) — Karpenter on an existing EKS cluster with Pod Identity, a scaling test, PDB examples, and a migration guide from Cluster Autoscaler.
* [Istio Security Lab](./k8s-istio/README.md) — Istio on Kind with STRICT mTLS, authorization by ServiceAccount and HTTP method, a custom CA with rotation, a canary upgrade, and an optional Ambient setup.
