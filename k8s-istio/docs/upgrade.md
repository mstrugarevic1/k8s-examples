# Upgrade Istio

The lab upgrades Istio with two control planes that run at the same time. Workloads move to the new one step by step, and can move back.

## Revisions and Tags

* A **revision** is one installed control plane, for example `istiod-1-31-6`.
* A **tag** is a name that points to a revision. This lab uses `mesh-stable`.

Namespace `shop` has the label `istio.io/rev: mesh-stable`. The upgrade moves the tag, so the label does not change.

Moving the tag does not change running pods. The sidecar is added when a pod is created, so a pod keeps its old proxy until it is restarted.

## Upgrade

```bash
make upgrade
```

1. Check the cluster with `istioctl x precheck`.
2. Install the new version next to the old one.
3. Start a loop that sends requests from `frontend` to `orders`.
4. Move `mesh-stable` to the new revision.
5. Restart `inventory`, `payments`, `orders`, and `reports`, one at a time.
6. Stop the loop and print the number of failed requests.
7. Restart `frontend`. It is last because the loop runs in its pod.
8. Check that all proxies have the new version, and run the tests.

During the upgrade, old and new proxies talk to each other. This works because both control planes mount the same `cacerts` secret, so all certificates have the same root. With self-signed CAs in separate clusters or installs, this is not guaranteed.

The request count is a measurement, not a guarantee. `orders` has 2 replicas and a 5-second `preStop` sleep, so a pod keeps serving while the proxies learn that it is going away.

## Rollback

```bash
make rollback
```

This moves the tag back, restarts all workloads, and runs the tests. The new control plane stays installed, so you can run `make upgrade` again.

A rollback works only while the old control plane is installed.

## Finish

```bash
make finish-upgrade
```

This stops if a pod still uses the old proxy. It then points the `default` tag to the new revision, so config validation does not depend on the old one, and removes the old control plane.
