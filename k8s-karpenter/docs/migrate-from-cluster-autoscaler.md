# Migrate from Cluster Autoscaler

This guide moves workloads from managed node groups to Karpenter nodes. It has not been tested on a live EKS cluster yet. Try it on a non-production cluster first.

**Important:** reducing `desiredSize` on a managed node group does not honor PodDisruptionBudgets (PDBs). Drain the nodes first. The Auto Scaling group (ASG) may also remove a different node than the one you drained, so terminate the drained instances explicitly.

```bash
export AWS_REGION=<region>
export CLUSTER_NAME=<cluster>
export NODE_GROUP=<existing-node-group>
```

With several node groups, keep 2 nodes in the one that runs the controller, and repeat steps 4 and 5 for the others.

## 1. Install Karpenter next to Cluster Autoscaler

Follow the [README](../README.md#prerequisites) and pin the controller to the existing node group:

```bash
make aws-setup
make install NODE_GROUP="$NODE_GROUP"
make apply
make verify
make test
kubectl delete -f examples/scale-test.yaml
```

The subnets tagged for Karpenter must cover every zone that has EBS volumes in use. A pod cannot move to a zone where its volume does not exist.

While both autoscalers run, both can add a node for the same pending pod. Keep this phase short.

## 2. Check PDBs and replica counts

```bash
kubectl get pdb -A
kubectl get deployments,statefulsets -A
```

* `ALLOWED DISRUPTIONS` of `0` blocks a drain. Add replicas or change the PDB.
* A workload with one replica is down while its pod moves. Add a replica, or plan for the downtime.
* A workload without a PDB can lose all replicas at once. Add one, see [`pdb-good.yaml`](../examples/pdb-good.yaml).

## 3. Scale Cluster Autoscaler to 0

The name and namespace can differ in your cluster. Note the current replica count for a rollback:

```bash
kubectl -n kube-system get deployment cluster-autoscaler
kubectl -n kube-system scale deployment cluster-autoscaler --replicas=0
```

If GitOps manages the Deployment, change the replica count there. Otherwise it is scaled up again.

## 4. Cordon and drain the old nodes in batches

List the nodes and choose 2 to keep, in different zones. Prefer the nodes that run the Karpenter controller:

```bash
kubectl get nodes -l "eks.amazonaws.com/nodegroup=$NODE_GROUP" -L topology.kubernetes.io/zone
kubectl -n kube-system get pods -l app.kubernetes.io/name=karpenter -o wide
```

Cordon all nodes that will be removed, so that evicted pods do not land on another old node:

```bash
kubectl cordon <old-node> <old-node> <old-node>
```

Drain one or two nodes at a time. `--delete-emptydir-data` deletes the data in `emptyDir` volumes:

```bash
kubectl drain <old-node> --ignore-daemonsets --delete-emptydir-data --timeout=15m
```

A timeout usually means that a PDB blocks the eviction. Fix the cause. Do not use `--disable-eviction`, because it bypasses PDBs.

Before the next batch, wait until all pods are `Running` and ready. The first command must return no pods. In the second, check the `READY` column:

```bash
kubectl get pods -A --field-selector='status.phase!=Running,status.phase!=Succeeded'
kubectl get pods -A | grep -v Completed
```

## 5. Remove the empty instances

Continue only when all old nodes are drained and all pods are `Running`.

Lower the minimum size first. This does not remove nodes, but the ASG rejects a termination that would go below the minimum:

```bash
aws eks update-nodegroup-config --cluster-name "$CLUSTER_NAME" --nodegroup-name "$NODE_GROUP" \
  --scaling-config minSize=2
aws eks wait nodegroup-active --cluster-name "$CLUSTER_NAME" --nodegroup-name "$NODE_GROUP"
```

The ASG can also replace nodes to balance zones, and this does not honor PDBs either. Suspend it while you remove instances:

```bash
ASG="$(aws eks describe-nodegroup --cluster-name "$CLUSTER_NAME" --nodegroup-name "$NODE_GROUP" \
  --query 'nodegroup.resources.autoScalingGroups[0].name' --output text)"
aws autoscaling suspend-processes --auto-scaling-group-name "$ASG" --scaling-processes AZRebalance
```

For each drained node, check that only DaemonSet pods are left, then terminate that exact instance:

```bash
NODE=<drained-node>
kubectl get pods -A --field-selector "spec.nodeName=$NODE"
INSTANCE_ID="$(kubectl get node "$NODE" -o jsonpath='{.spec.providerID}' | awk -F/ '{print $NF}')"
aws autoscaling terminate-instance-in-auto-scaling-group \
  --instance-id "$INSTANCE_ID" --should-decrement-desired-capacity
```

`--should-decrement-desired-capacity` lowers the desired size by one. Without it, the ASG starts a replacement.

When 2 nodes are left, resume the process and check that the minimum and desired sizes are both 2:

```bash
aws autoscaling resume-processes --auto-scaling-group-name "$ASG" --scaling-processes AZRebalance
aws eks describe-nodegroup --cluster-name "$CLUSTER_NAME" --nodegroup-name "$NODE_GROUP" \
  --query nodegroup.scalingConfig
kubectl get nodes -L karpenter.sh/nodepool,eks.amazonaws.com/nodegroup
```

Keep these 2 nodes. They run the Karpenter controller.

## Rollback

Before step 5, uncordon the old nodes and scale Cluster Autoscaler back to its previous replica count. After step 5, also raise the node group size first.

## References

* [Karpenter: Migrating from Cluster Autoscaler](https://karpenter.sh/docs/getting-started/migrating-from-cas/)
* [Karpenter: Disruption](https://karpenter.sh/docs/concepts/disruption/)
* [Amazon EKS Best Practices: Karpenter](https://docs.aws.amazon.com/eks/latest/best-practices/karpenter.html)
* [Amazon EKS: Managed node groups](https://docs.aws.amazon.com/eks/latest/userguide/managed-node-groups.html)
* [AWS CLI: terminate-instance-in-auto-scaling-group](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/terminate-instance-in-auto-scaling-group.html)
