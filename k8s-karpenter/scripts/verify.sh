#!/usr/bin/env bash
set -euo pipefail

kubectl -n kube-system rollout status deployment/karpenter --timeout=2m
kubectl wait --for=condition=Ready ec2nodeclass/default nodepool/default --timeout=2m

echo "==> controller pods"
kubectl -n kube-system get pods -l app.kubernetes.io/name=karpenter -o wide
echo "==> NodePool and NodeClaims"
kubectl get nodepools,nodeclaims
echo "==> nodes created by Karpenter"
kubectl get nodes -l karpenter.sh/nodepool -L karpenter.sh/nodepool,node.kubernetes.io/instance-type

echo "controller, EC2NodeClass, and NodePool are ready"
echo "node creation is tested by \"make test\", not by this target"
