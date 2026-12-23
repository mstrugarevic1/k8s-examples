# Karpenter on an Existing EKS Cluster

This example installs Karpenter on an EKS cluster that already exists. It is intended for platform engineers who want to test node autoscaling with Karpenter, or plan a move from Cluster Autoscaler.

It has not been tested on a live EKS cluster yet. Only static checks were run: shell linting, chart rendering, and schema validation.

## Table of Contents

* [Purpose](#purpose)
* [How It Works](#how-it-works)
* [Prerequisites](#prerequisites)
* [Install](#install)
* [Test Scaling](#test-scaling)
* [Verify](#verify)
* [Migrate from Cluster Autoscaler](#migrate-from-cluster-autoscaler)
* [Limitations](#limitations)
* [Cleanup](#cleanup)

## Purpose

The example demonstrates how to:

* create the AWS resources for Karpenter with the official CloudFormation template;
* give the controller AWS access with EKS Pod Identity;
* install the Helm chart with a pinned version;
* define one `NodePool` and one `EC2NodeClass`; and
* see how a PodDisruptionBudget (PDB) allows or blocks a node drain.

## How It Works

<p align="center">
  <img src="docs/images/karpenter-architecture.png" alt="Karpenter sees pending pods, launches an EC2 node that fits, and removes empty nodes" width="80%">
</p>

1. Karpenter sees pods that the scheduler cannot place.
2. It reads the `NodePool` and `EC2NodeClass`, and launches an EC2 instance that fits the pods.
3. The node joins the cluster.
4. The pods start on the new node.
5. Karpenter consolidates: it removes empty nodes, and moves pods from underused nodes to fewer or cheaper ones.

EC2 interruption events, such as a Spot warning, reach the controller through EventBridge and an SQS queue. Karpenter then drains the node before AWS takes it back. The `NodePool` in this example uses only on-demand instances, so Spot warnings apply only if you add `spot` to it.

Karpenter adds nodes for unschedulable pods, not because of CPU load. It looks at pod resource requests. To scale on load, use an HPA: it adds pods, and Karpenter adds nodes if those pods do not fit.

The controller runs on a small managed node group with 2 nodes, one replica per node. The chart already keeps it off nodes that Karpenter creates.

`limits.cpu: 100` in the `NodePool` is the total vCPU of all nodes in that `NodePool`, not CPU usage. When the limit is reached, Karpenter stops adding nodes and new pods stay `Pending`.

## Prerequisites

Tools:

* `aws` CLI v2, `eksctl`, `kubectl`, and Helm
* `make` and `curl`
* Ruby, `shellcheck`, and `kubeconform` for `make validate`

Cluster:

* A Kubernetes version [supported by this Karpenter release](https://karpenter.sh/docs/upgrading/compatibility/)
* A managed node group with 2 nodes, each with 1 vCPU and 1 GiB of memory free for a controller replica
* The `eks-pod-identity-agent` add-on
* Access entries enabled: authentication mode `API` or `API_AND_CONFIG_MAP`
* The tag `karpenter.sh/discovery=<cluster>` on the private subnets and on exactly one node security group

Set the variables. The kubectl context must point to the same cluster:

```bash
export AWS_REGION=<region>
export CLUSTER_NAME=<cluster>
aws eks update-kubeconfig --name "$CLUSTER_NAME"
```

Check the add-on and the authentication mode:

```bash
aws eks describe-addon --cluster-name "$CLUSTER_NAME" --addon-name eks-pod-identity-agent --query addon.status
aws eks describe-cluster --name "$CLUSTER_NAME" --query cluster.accessConfig.authenticationMode
```

Tag the subnets and the security group:

```bash
aws ec2 create-tags \
  --resources <private-subnet-id> <private-subnet-id> <node-security-group-id> \
  --tags "Key=karpenter.sh/discovery,Value=$CLUSTER_NAME"
```

Use the security group that the existing nodes use. With more than one tagged group, Karpenter attaches all of them to its nodes, and the AWS load balancer integration can fail if more than one has the cluster tag.

## Install

Optionally run the static checks. They do not need a cluster:

```bash
make validate
```

Create the AWS resources:

```bash
make aws-setup
```

The script checks the prerequisites, shows the account, region, and cluster, and asks for confirmation. It is safe to run twice. It creates:

* the CloudFormation stack `Karpenter-<cluster>` with the node role, the controller policies, and an SQS queue for interruption events;
* a Pod Identity association for `kube-system/karpenter`;
* an access entry of type `EC2_LINUX` for the node role; and
* the EC2 Spot service-linked role, if it is missing.

Install the controller:

```bash
make install
```

If the cluster has more than one node group, pin the controller to one of them. Pass the same value on every later `make install`:

```bash
make install NODE_GROUP=<node-group>
```

The AMI version is pinned in [`manifests/ec2nodeclass.yaml`](manifests/ec2nodeclass.yaml). List the versions available for the cluster:

```bash
K8S_VERSION="$(aws eks describe-cluster --name "$CLUSTER_NAME" --query cluster.version --output text)"
aws ssm get-parameters-by-path --recursive \
  --path "/aws/service/eks/optimized-ami/$K8S_VERSION/amazon-linux-2023/x86_64/standard" \
  --query 'Parameters[].Name' --output text | grep -oE 'v[0-9]{8}' | sort -u | tail -5
```

If the pinned version is not in the list, change the alias. Do not use `@latest`: every new AMI release then replaces the nodes.

Create the `EC2NodeClass` and `NodePool`:

```bash
make apply
```

## Test Scaling

This starts real EC2 instances, which cost money. The test creates five pods that request 1 vCPU each and can run only on Karpenter nodes:

```bash
make test
```

Watch the nodes in a second terminal:

```bash
kubectl get nodeclaims -w
```

Delete the test. After `consolidateAfter` (1 minute), Karpenter removes the empty nodes:

```bash
kubectl delete -f examples/scale-test.yaml
```

The two PDB examples show the effect on a drain:

* [`examples/pdb-good.yaml`](examples/pdb-good.yaml): three replicas, `maxUnavailable: 1`. A drain moves the pods one at a time.
* [`examples/pdb-blocks-drain.yaml`](examples/pdb-blocks-drain.yaml): one replica, `minAvailable: 1`. The pod can never be evicted, so a drain does not finish.

```bash
kubectl apply -f examples/pdb-good.yaml -f examples/pdb-blocks-drain.yaml
kubectl get pdb -n default
kubectl delete -f examples/pdb-good.yaml -f examples/pdb-blocks-drain.yaml
```

`ALLOWED DISRUPTIONS` is `1` for the first and `0` for the second.

## Verify

```bash
make verify
```

This target checks the controller rollout and that the `EC2NodeClass` and `NodePool` are `Ready`. It does not create nodes.

If something is not ready, check the conditions and the controller log:

```bash
kubectl describe ec2nodeclass default
kubectl logs -n kube-system -l app.kubernetes.io/name=karpenter -c controller --tail=100
```

## Migrate from Cluster Autoscaler

See [`docs/migrate-from-cluster-autoscaler.md`](docs/migrate-from-cluster-autoscaler.md).

## Limitations

* Not tested on a live EKS cluster yet.
* Not for EKS Auto Mode, which has its own managed Karpenter.
* One `NodePool`: amd64, Linux, on-demand. The setup prepares Spot, but the `NodePool` does not use it.
* A blocking PDB or a `karpenter.sh/do-not-disrupt` pod can hold a node past `expireAfter`, because `terminationGracePeriod` is not set.
* The pinned AMI gets no security patches until you change the alias.
* Helm installs the CRDs only on the first install. Before an upgrade, read the [upgrade guide](https://karpenter.sh/docs/upgrading/upgrade-guide/) and update the CRDs.
* `make aws-setup` does not change an existing Pod Identity association. If a newer template adds a controller policy, attach it to the role yourself.

## Cleanup

Pods on Karpenter nodes are evicted. They stay `Pending` if the remaining nodes have no room, so add capacity to the managed node group first.

```bash
make clean
```

The script asks for confirmation, then:

1. deletes the examples and the `NodePool`, and waits until the Karpenter nodes are gone;
2. deletes the `EC2NodeClass`, so the controller can remove its instance profile;
3. uninstalls the Helm release; and
4. deletes the Pod Identity association, the access entry, and the CloudFormation stack.

The order matters. If Karpenter is uninstalled first, nothing removes its EC2 instances and they stay behind. If the nodes are not gone after 30 minutes, the script stops before the uninstall. The usual cause is a PDB that blocks the drain.

The Karpenter CRDs, the `karpenter.sh/discovery` tags, and the account-wide EC2 Spot service-linked role are retained.
