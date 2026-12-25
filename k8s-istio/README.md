# Istio Security Lab

This example runs Istio on a local Kind cluster. It is intended for platform engineers who want to see how mTLS, authorization, a custom CA, and an Istio upgrade work.

It has been tested on macOS (Apple silicon) with the versions in [`versions.env`](versions.env): the sidecar setup, the CA rotation, the upgrade with rollback, and the Ambient setup. It has not been tested on Linux.

## Table of Contents

* [Purpose](#purpose)
* [How It Works](#how-it-works)
* [Prerequisites](#prerequisites)
* [Quick Start](#quick-start)
* [Test](#test)
* [Guides](#guides)
* [Limitations](#limitations)
* [Cleanup](#cleanup)

## Purpose

The example demonstrates how to:

* require mTLS between services with `PeerAuthentication`;
* allow requests by ServiceAccount and HTTP method with `AuthorizationPolicy`;
* use your own CA, and replace the intermediate CA;
* upgrade Istio with two control planes and a revision tag; and
* run the same rules in Ambient mode (optional).

## How It Works

<p align="center">
  <img src="docs/images/istio-service-map.png" alt="Allowed requests between frontend, orders, inventory, payments, and reports, and a legacy client without a sidecar" width="80%">
</p>

Namespace `shop` is in the mesh. Namespace `legacy` is not.

| Caller | Target | Allowed methods |
| --- | --- | --- |
| `frontend` | `orders` | GET, POST |
| `frontend` | `inventory` | GET |
| `orders` | `inventory` | GET, POST |
| `orders` | `payments` | POST |
| `reports` | `orders` | GET |

Every other request inside `shop` returns 403. `legacy-client` has no sidecar and no certificate, so its plaintext connection is reset.

Each service has its own ServiceAccount. Istio puts it into the workload certificate, for example `spiffe://cluster.local/ns/shop/sa/orders`. The policies check this identity, not the IP address.

## Prerequisites

* Docker, with about 4 GiB of free memory
* kind v0.33.0 or newer
* `kubectl`, `jq`, `openssl`, `curl`, and `make`
* `shellcheck` and `kubeconform` for `make validate`

`make tools` downloads both `istioctl` versions into `bin/`. The versions are pinned in [`versions.env`](versions.env).

If other kind clusters are running, the nodes may fail to start with `could not find a log line that matches "Reached target"`. The usual cause is the inotify limit, see [the kind documentation](https://kind.sigs.k8s.io/docs/user/known-issues/#pod-errors-due-to-too-many-open-files).

## Quick Start

```bash
make up
make test
make show-cert APP=orders
make rotate-ca
make upgrade
make finish-upgrade
make clean
```

The lab uses its own kubeconfig, so it does not change your other clusters. Set it before you use `kubectl` directly:

```bash
export KUBECONFIG="$PWD/.kube/config"
```

Run `make help` to list all targets.

## Test

```bash
make test
```

The script sends GET and POST between all pairs of services, 40 requests in total. It expects 200 for the pairs in the table and 403 for the rest. It then checks that `legacy-client` cannot connect to any service.

```text
PASS frontend -> orders GET 200
PASS frontend -> inventory POST 403
PASS legacy-client -> orders GET 000
```

`000` means that the connection failed and there was no HTTP response.

To see the traffic in Kiali, run these in two terminals:

```bash
make traffic
make kiali
```

`make validate` runs the static checks. It needs no cluster, but it needs `make tools` first.

## Guides

* [Custom CA](docs/custom-ca.md): the certificate chain and the CA rotation
* [Upgrade](docs/upgrade.md): revisions, tags, and rollback
* [Ambient mode](docs/ambient.md): the same rules without sidecars

## Limitations

* A local lab, not for production.
* The CA keys, including the root key, are on the local disk in `certs/`.
* No root CA rotation.
* No upgrade in Ambient mode.
* No migration from sidecar to Ambient mode. Ambient uses a new cluster.

## Cleanup

```bash
make clean
```

This deletes the kind cluster, `certs/`, and `.kube/`. The `istioctl` files in `bin/` are retained.
