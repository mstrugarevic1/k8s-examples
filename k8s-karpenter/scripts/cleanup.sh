#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

: "${CLUSTER_NAME:?set CLUSTER_NAME}"
AWS_REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-$(aws configure get region || true)}}"
: "${AWS_REGION:?set AWS_REGION}"
export AWS_REGION

stack="Karpenter-$CLUSTER_NAME"
node_role="KarpenterNodeRole-$CLUSTER_NAME"

fail() { echo "$*" >&2; exit 1; }

account="$(aws sts get-caller-identity --query Account --output text)"
endpoint="$(aws eks describe-cluster --name "$CLUSTER_NAME" --query cluster.endpoint --output text)"
[[ "$(kubectl config view --minify -o 'jsonpath={.clusters[0].cluster.server}')" == "$endpoint" ]] ||
  fail "the current kubectl context does not point to $CLUSTER_NAME"

crds="$(kubectl get crd nodepools.karpenter.sh ec2nodeclasses.karpenter.k8s.aws --ignore-not-found -o name)"
if [[ -n "$crds" ]]; then
  others="$(kubectl get nodepools,ec2nodeclasses -o name | grep -v '/default$' || true)"
  [[ -z "$others" ]] || fail "delete these resources first, they are not part of this example: $others"
fi

echo "Account:  $account"
echo "Region:   $AWS_REGION"
echo "Cluster:  $CLUSTER_NAME"
echo "This drains and deletes all Karpenter nodes, then removes Karpenter and its AWS resources."
read -r -p "Continue? [y/N] " answer
[[ "$answer" == [yY] ]] || fail "aborted"

if [[ -n "$crds" ]]; then
  echo "==> examples and NodePool"
  # pdb-blocks-drain would stop the node drain, so the examples go first.
  kubectl delete -f examples/ --ignore-not-found
  kubectl delete nodepool default --ignore-not-found

  echo "==> waiting for Karpenter nodes to be removed"
  deadline=$((SECONDS + 1800))
  while true; do
    claims="$(kubectl get nodeclaims -o name)"
    [[ -n "$claims" ]] || break
    ((SECONDS < deadline)) || fail "NodeClaims still exist, Karpenter was not uninstalled. Check PodDisruptionBudgets: $claims"
    sleep 15
  done

  # The controller removes the instance profile. It must still run at this point.
  kubectl delete ec2nodeclass default --ignore-not-found --timeout=5m
fi

instances="$(aws ec2 describe-instances --filters \
  "Name=tag:kubernetes.io/cluster/$CLUSTER_NAME,Values=owned" \
  "Name=tag-key,Values=karpenter.sh/nodepool" \
  "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)"
[[ -z "$instances" ]] || fail "Karpenter instances still exist, Karpenter was not uninstalled: $instances"

echo "==> Helm release"
helm uninstall karpenter --namespace kube-system --ignore-not-found --wait

echo "==> Pod Identity association"
association="$(aws eks list-pod-identity-associations --cluster-name "$CLUSTER_NAME" \
  --namespace kube-system --service-account karpenter --query 'associations[].associationId' --output text)"
if [[ -n "$association" ]]; then
  eksctl delete podidentityassociation --cluster "$CLUSTER_NAME" --region "$AWS_REGION" \
    --namespace kube-system --service-account-name karpenter
fi

echo "==> access entry"
entry="$(aws eks list-access-entries --cluster-name "$CLUSTER_NAME" \
  --query "accessEntries[?ends_with(@, ':role/$node_role')]" --output text)"
if [[ -n "$entry" ]]; then
  aws eks delete-access-entry --cluster-name "$CLUSTER_NAME" --principal-arn "$entry"
fi

echo "==> CloudFormation stack"
aws cloudformation delete-stack --stack-name "$stack"
aws cloudformation wait stack-delete-complete --stack-name "$stack"

echo "Karpenter and its AWS resources removed"
echo "retained: Karpenter CRDs and the account-wide EC2 Spot service-linked role"
