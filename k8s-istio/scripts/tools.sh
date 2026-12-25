#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source versions.env

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) platform=osx-arm64 ;;
  Darwin-x86_64) platform=osx-amd64 ;;
  Linux-x86_64) platform=linux-amd64 ;;
  Linux-aarch64 | Linux-arm64) platform=linux-arm64 ;;
  *) echo "unsupported platform: $(uname -s) $(uname -m)" >&2; exit 1 ;;
esac

mkdir -p bin
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/k8s-istio-tools.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

for version in "$ISTIO_OLD" "$ISTIO_NEW"; do
  if [[ -x "bin/istioctl-$version" ]]; then
    echo "already exists: bin/istioctl-$version"
    continue
  fi
  echo "==> istioctl $version ($platform)"
  curl -fsSL "https://github.com/istio/istio/releases/download/$version/istioctl-$version-$platform.tar.gz" |
    tar -xz -C "$work_dir" istioctl
  mv "$work_dir/istioctl" "bin/istioctl-$version"
done
