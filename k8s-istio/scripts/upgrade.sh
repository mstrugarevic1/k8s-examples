#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source versions.env
export KUBECONFIG="$PWD/.kube/config"

old_rev="${ISTIO_OLD//./-}"
new_rev="${ISTIO_NEW//./-}"
old_istioctl="bin/istioctl-$ISTIO_OLD"
new_istioctl="bin/istioctl-$ISTIO_NEW"

fail() { echo "$*" >&2; exit 1; }

restart() {
  local app
  for app in "$@"; do
    kubectl rollout restart "deployment/$app" -n shop
    kubectl rollout status "deployment/$app" -n shop --timeout=5m
  done
}

# Prints "<pod> <proxy image>". Skips pods that are shutting down.
# The proxy is in initContainers when it runs as a native sidecar.
proxy_images() {
  kubectl get pods -n shop -o json | jq -r '
    .items[] | select(.metadata.deletionTimestamp == null)
    | [.metadata.name,
       ([.spec.containers[], .spec.initContainers[]?] | map(select(.name == "istio-proxy").image) | first // "no-proxy")]
    | join(" ")'
}

check_proxies() {
  local version="$1" images wrong
  images="$(proxy_images)"
  [[ -n "$images" ]] || fail "no pods found in shop"
  wrong="$(grep -vE ":${version//./\\.}(-|\$)" <<<"$images" || true)"
  [[ -z "$wrong" ]] || fail "these pods do not run proxy $version:
$wrong"
  echo "all shop pods run proxy $version"
}

stop_loop() { kubectl exec -n shop deploy/frontend -c curl -- touch /tmp/stop-loop; }

start() {
  echo "==> precheck"
  "$new_istioctl" x precheck

  echo "==> install $ISTIO_NEW next to $ISTIO_OLD"
  # Same flags as "make install".
  "$new_istioctl" install -y \
    --revision="$new_rev" \
    --set profile=minimal \
    --set meshConfig.defaultConfig.proxyMetadata.SECRET_TTL=1h
  kubectl rollout status "deployment/istiod-$new_rev" -n istio-system --timeout=5m

  echo "==> request loop: frontend -> orders"
  local loop_pid total failures
  loop_result="$(mktemp "${TMPDIR:-/tmp}/k8s-istio-loop.XXXXXX")"
  trap 'stop_loop >/dev/null 2>&1 || true; rm -f "$loop_result"' EXIT
  # shellcheck disable=SC2016
  kubectl exec -n shop deploy/frontend -c curl -- sh -c '
    rm -f /tmp/stop-loop
    total=0
    failures=0
    while [ ! -f /tmp/stop-loop ]; do
      code="$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 http://orders.shop/anything/orders)"
      total=$((total + 1))
      [ "$code" = 200 ] || failures=$((failures + 1))
      sleep 0.2
    done
    echo "$total $failures"' >"$loop_result" &
  loop_pid=$!

  echo "==> move the tag and restart the workloads"
  "$new_istioctl" tag set mesh-stable --revision "$new_rev" --overwrite -y
  restart inventory payments orders reports

  stop_loop
  wait "$loop_pid" || fail "the request loop stopped early, so there is no result"
  read -r total failures <"$loop_result"
  echo "requests during the upgrade: $total, failed: $failures"

  # Last, because the loop ran in this pod.
  restart frontend
  check_proxies "$ISTIO_NEW"

  echo "==> tests"
  scripts/test.sh
}

rollback() {
  kubectl get deployment "istiod-$old_rev" -n istio-system >/dev/null 2>&1 ||
    fail "istiod $ISTIO_OLD is not installed, so a rollback is not possible"
  "$old_istioctl" tag set mesh-stable --revision "$old_rev" --overwrite -y
  restart inventory payments orders reports frontend
  check_proxies "$ISTIO_OLD"

  echo "==> tests"
  scripts/test.sh
}

finish() {
  check_proxies "$ISTIO_NEW"
  # Config validation must not point to the old revision.
  "$new_istioctl" tag set default --revision "$new_rev" --overwrite -y
  "$old_istioctl" uninstall --revision="$old_rev" -y

  echo "==> tests"
  scripts/test.sh
  kubectl get deployments -n istio-system -l app=istiod
}

case "${1:-}" in
  start) start ;;
  rollback) rollback ;;
  finish) finish ;;
  *) fail "usage: $0 start|rollback|finish" ;;
esac
