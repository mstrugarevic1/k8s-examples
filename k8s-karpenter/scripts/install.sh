#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source versions.env

: "${CLUSTER_NAME:?set CLUSTER_NAME}"

args=(
  --version "$KARPENTER_VERSION"
  --namespace kube-system
  -f values/karpenter.yaml
  --set-string "settings.clusterName=$CLUSTER_NAME"
  --set-string "settings.interruptionQueue=$CLUSTER_NAME"
)
# Optional: pin the controller to one managed node group.
if [[ -n "${NODE_GROUP:-}" ]]; then
  args+=(--set-string "nodeSelector.eks\.amazonaws\.com/nodegroup=$NODE_GROUP")
fi

helm upgrade --install karpenter oci://public.ecr.aws/karpenter/karpenter "${args[@]}" --wait --timeout 5m
