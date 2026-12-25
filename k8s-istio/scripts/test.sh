#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
export KUBECONFIG="$PWD/.kube/config"

services="frontend orders inventory payments reports"
passed=0
failed=0

expected_code() {
  case "$1 $2 $3" in
    "frontend orders GET" | "frontend orders POST") echo 200 ;;
    "frontend inventory GET") echo 200 ;;
    "orders inventory GET" | "orders inventory POST") echo 200 ;;
    "orders payments POST") echo 200 ;;
    "reports orders GET") echo 200 ;;
    *) echo 403 ;;
  esac
}

# curl prints 000 when the connection fails. The output is empty if kubectl itself fails.
request() {
  kubectl exec -n "$1" "deploy/$2" -c curl -- \
    curl -s -o /dev/null -w '%{http_code}' --max-time 5 -X "$4" \
    "http://$3.shop/anything/$3" 2>/dev/null || true
}

check() {
  local namespace="$1" from="$2" to="$3" method="$4" expected="$5" code
  # Policies take a few seconds to reach the proxies.
  local deadline=$((SECONDS + 30))
  while true; do
    code="$(request "$namespace" "$from" "$to" "$method")"
    if [[ "$code" == "$expected" ]]; then
      echo "PASS $from -> $to $method $code"
      passed=$((passed + 1))
      return
    fi
    ((SECONDS < deadline)) || break
    sleep 2
  done
  echo "FAIL $from -> $to $method ${code:-no response}, expected $expected"
  failed=$((failed + 1))
}

for from in $services; do
  for to in $services; do
    [[ "$from" != "$to" ]] || continue
    for method in GET POST; do
      check shop "$from" "$to" "$method" "$(expected_code "$from" "$to" "$method")"
    done
  done
done

for to in $services; do
  # Without this check, a DNS error would also give 000 and count as a pass.
  if kubectl exec -n legacy deploy/legacy-client -c curl -- getent hosts "$to.shop" >/dev/null; then
    check legacy legacy-client "$to" GET 000
  else
    echo "FAIL legacy-client -> $to: DNS lookup failed"
    failed=$((failed + 1))
  fi
done

echo "passed: $passed, failed: $failed"
((failed == 0))
