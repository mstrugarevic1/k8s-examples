#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source versions.env

for command in kubeconform shellcheck; do
  command -v "$command" >/dev/null || { echo "missing required tool: $command" >&2; exit 1; }
done
istioctl="bin/istioctl-$ISTIO_NEW"
[[ -x "$istioctl" ]] || { echo "missing $istioctl, run \"make tools\" first" >&2; exit 1; }

echo "==> shell scripts"
for script in scripts/*.sh; do
  bash -n "$script"
done
shellcheck scripts/*.sh

echo "==> Kubernetes manifests"
kubeconform -strict -summary -skip PeerAuthentication,AuthorizationPolicy,Gateway manifests

echo "==> Istio manifests"
"$istioctl" validate -f manifests/mtls -f manifests/authz

echo "==> no keys in git"
# Also checks new files that are not committed yet.
files="$(git ls-files --cached --others --exclude-standard -- '*.pem' '*.key')"
[[ -z "$files" ]] || { echo "key or certificate files found: $files" >&2; exit 1; }
if git grep --untracked -lI 'PRIVATE KEY' -- . ':!scripts/validate.sh'; then
  echo "private key found" >&2
  exit 1
fi

echo "validation passed"
