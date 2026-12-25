#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source versions.env
export KUBECONFIG="$PWD/.kube/config"

app="${1:?usage: $0 <app>}"

# Use the newest pod. After a restart, "deploy/<app>" can still pick an old one.
pod="$(kubectl get pods -n shop -l "app.kubernetes.io/name=$app" \
  --sort-by=.metadata.creationTimestamp -o name | tail -n 1)"
[[ -n "$pod" ]] || { echo "no pod found for $app" >&2; exit 1; }

"bin/istioctl-$ISTIO_NEW" proxy-config secret "$pod" -n shop -o json |
  jq -r '.dynamicActiveSecrets[] | select(.name == "default")
         | .secret.tlsCertificate.certificateChain.inlineBytes' |
  base64 -d | openssl x509 -noout -text |
  grep -E 'Issuer:|Not Before|Not After|URI:' | sed 's/^ *//'
