#!/usr/bin/env bash
set -euo pipefail
umask 077

cd "$(dirname "$0")/.."
export KUBECONFIG="$PWD/.kube/config"

fail() { echo "$*" >&2; exit 1; }

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/k8s-istio-certs.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

create_root() {
  cat >"$work_dir/root.cnf" <<'EOF'
[req]
prompt = no
distinguished_name = dn
x509_extensions = ext
[dn]
O = Istio
CN = Istio Root CA
[ext]
basicConstraints = critical, CA:true
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
EOF
  openssl genrsa -out certs/root-key.pem 4096
  openssl req -x509 -new -sha256 -days 3650 -config "$work_dir/root.cnf" \
    -key certs/root-key.pem -out certs/root-cert.pem
}

create_intermediate() {
  local number="$1"
  cat >"$work_dir/intermediate.cnf" <<EOF
[req]
prompt = no
distinguished_name = dn
[dn]
O = Istio
CN = Istio Intermediate CA $number
[ext]
basicConstraints = critical, CA:true, pathlen:0
keyUsage = critical, digitalSignature, keyCertSign, cRLSign
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
EOF
  openssl genrsa -out "$work_dir/ca-key.pem" 4096
  openssl req -new -sha256 -config "$work_dir/intermediate.cnf" \
    -key "$work_dir/ca-key.pem" -out "$work_dir/ca.csr"
  openssl x509 -req -sha256 -days 365 -in "$work_dir/ca.csr" \
    -CA certs/root-cert.pem -CAkey certs/root-key.pem -set_serial "0x$(openssl rand -hex 8)" \
    -extfile "$work_dir/intermediate.cnf" -extensions ext -out "$work_dir/ca-cert.pem"
  cat "$work_dir/ca-cert.pem" certs/root-cert.pem >"$work_dir/cert-chain.pem"
  # Replace the current files only if the new certificate is valid.
  openssl verify -CAfile certs/root-cert.pem "$work_dir/ca-cert.pem"
  mv "$work_dir/ca-key.pem" "$work_dir/ca-cert.pem" "$work_dir/cert-chain.pem" certs/
}

# The root key is not in this list. It never goes into the cluster.
apply_secret() {
  openssl verify -CAfile certs/root-cert.pem certs/ca-cert.pem
  kubectl create namespace istio-system --dry-run=client -o yaml | kubectl apply -f -
  kubectl create secret generic cacerts -n istio-system \
    --from-file=certs/ca-cert.pem --from-file=certs/ca-key.pem \
    --from-file=certs/root-cert.pem --from-file=certs/cert-chain.pem \
    --dry-run=client -o yaml | kubectl apply -f -
}

init() {
  mkdir -p certs
  if [[ -f certs/root-cert.pem && -f certs/root-key.pem ]]; then
    echo "reusing the root CA in certs/"
  else
    create_root
  fi
  if [[ -f certs/cert-chain.pem ]]; then
    echo "reusing the intermediate CA in certs/"
  else
    create_intermediate 1
  fi
  apply_secret
}

wait_for_reload() {
  local since="$1" deadline=$((SECONDS + 180)) pods pod logs
  pods="$(kubectl get pods -n istio-system -l app=istiod -o name)"
  [[ -n "$pods" ]] || fail "no istiod pod found"
  for pod in $pods; do
    echo "waiting for $pod to load the new intermediate CA"
    while true; do
      logs="$(kubectl logs -n istio-system "$pod" --since-time="$since")"
      [[ "$logs" != *"Istiod has detected the newly added intermediate CA"* ]] || break
      ((SECONDS < deadline)) || fail "$pod did not load the new intermediate CA in 3 minutes"
      sleep 5
    done
  done
}

rotate() {
  [[ -f certs/root-key.pem && -f certs/ca-cert.pem ]] || fail "no CA in certs/, run \"make certs\" first"
  local number since
  number="$(openssl x509 -in certs/ca-cert.pem -noout -subject | sed 's/.*Istio Intermediate CA //')"
  # Use the clock of the cluster, because the local clock can differ.
  since="$(kubectl exec -n shop deploy/orders -c curl -- date -u +%Y-%m-%dT%H:%M:%SZ)"

  echo "==> intermediate CA $((number + 1)), signed by the same root"
  create_intermediate "$((number + 1))"
  apply_secret
  wait_for_reload "$since"

  echo "==> restart orders only"
  kubectl rollout restart deployment/orders -n shop
  kubectl rollout status deployment/orders -n shop --timeout=5m
  for app in orders payments; do
    echo "==> certificate of $app"
    scripts/show-cert.sh "$app"
  done

  echo "==> tests"
  scripts/test.sh
}

case "${1:-}" in
  init) init ;;
  rotate) rotate ;;
  *) fail "usage: $0 init|rotate" ;;
esac
