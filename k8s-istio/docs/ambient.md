# Ambient Mode

Ambient mode runs the mesh without sidecars. This part is optional and uses its own cluster:

```bash
make clean
make ambient
```

The target installs the new Istio version, deploys the same services, and runs the same tests. The expected results are the same.

## What Changes

<p align="center">
  <img src="images/istio-data-plane-modes.png" alt="Traffic path with sidecars, with ztunnel only, and with ztunnel and a waypoint" width="80%">
</p>

This lab uses the third model, with a waypoint.

| | Sidecar | Ambient |
| --- | --- | --- |
| mTLS | proxy in every pod | ztunnel, one per node |
| HTTP rules | proxy of the target pod | waypoint, one for the namespace |
| Join the mesh | restart the pods | label the namespace |

Requests go from the ztunnel on the caller's node to the waypoint, and then to the ztunnel on the target's node.

`PeerAuthentication` is the same file in both modes. With `STRICT`, ztunnel rejects the plaintext connection from `legacy-client`.

## Why the Policies Differ

ztunnel works at L4. It knows the caller identity, but not the HTTP method. Rules with methods must run in the waypoint.

* **`orders`, `inventory`, `payments`** use `targetRefs` to the Service instead of `selector`. This attaches them to the waypoint.
* **`deny-all`** is attached to the waypoint. A namespace-wide policy would also apply in ztunnel, and block the traffic from the waypoint to the pods.
* **`only-from-waypoint`** is new. The waypoint can be bypassed, for example with a request to a pod IP. This policy runs in ztunnel and allows only the identity of the waypoint.

`only-from-waypoint` selects pods with the label `app.kubernetes.io/part-of: k8s-istio`. The waypoint pod must not have this label, or it would block its own callers.

Do not apply `authz/sidecar.yaml` in this mode, because of its namespace-wide `deny-all`.

## Not Supported Here

`make show-cert`, `make rotate-ca`, `make upgrade`, `make rollback`, and `make finish-upgrade` are for sidecar mode only. They stop with a message on an Ambient cluster.
