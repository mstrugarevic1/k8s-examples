#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source versions.env

: "${CLUSTER_NAME:?set CLUSTER_NAME}"
AWS_REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-$(aws configure get region || true)}}"
: "${AWS_REGION:?set AWS_REGION}"
export AWS_REGION

stack="Karpenter-$CLUSTER_NAME"
node_role="KarpenterNodeRole-$CLUSTER_NAME"
template_url="https://raw.githubusercontent.com/aws/karpenter-provider-aws/v${KARPENTER_VERSION}/website/content/en/preview/getting-started/getting-started-with-karpenter/cloudformation.yaml"

fail() { echo "$*" >&2; exit 1; }

echo "==> prerequisites (read-only)"
account="$(aws sts get-caller-identity --query Account --output text)"
auth_mode="$(aws eks describe-cluster --name "$CLUSTER_NAME" --query cluster.accessConfig.authenticationMode --output text)"
[[ "$auth_mode" == API* ]] || fail "access entries are not enabled (authenticationMode: $auth_mode)"
aws eks describe-addon --cluster-name "$CLUSTER_NAME" --addon-name eks-pod-identity-agent >/dev/null ||
  fail "the eks-pod-identity-agent add-on is required"

tag_filter="Name=tag:karpenter.sh/discovery,Values=$CLUSTER_NAME"
subnets="$(aws ec2 describe-subnets --filters "$tag_filter" --query 'Subnets[].SubnetId' --output text)"
groups="$(aws ec2 describe-security-groups --filters "$tag_filter" --query 'SecurityGroups[].GroupId' --output text)"
[[ -n "$subnets" ]] || fail "no subnet has the tag karpenter.sh/discovery=$CLUSTER_NAME"
[[ "$(wc -w <<<"$groups")" -eq 1 ]] ||
  fail "exactly one security group must have the tag karpenter.sh/discovery=$CLUSTER_NAME, found: ${groups:-none}"

echo
echo "Account:         $account"
echo "Region:          $AWS_REGION"
echo "Cluster:         $CLUSTER_NAME"
echo "Subnets:         $subnets"
echo "Security group:  $groups"
echo "This creates or updates stack $stack, a Pod Identity association, an access entry, and the EC2 Spot service-linked role."
read -r -p "Continue? [y/N] " answer
[[ "$answer" == [yY] ]] || fail "aborted"

echo "==> CloudFormation stack"
template="$(mktemp "${TMPDIR:-/tmp}/karpenter-cfn.XXXXXX")"
trap 'rm -f "$template"' EXIT
curl -fsSL "$template_url" -o "$template"
aws cloudformation deploy \
  --stack-name "$stack" \
  --template-file "$template" \
  --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides "ClusterName=$CLUSTER_NAME" \
  --no-fail-on-empty-changeset

echo "==> Pod Identity association"
association="$(aws eks list-pod-identity-associations --cluster-name "$CLUSTER_NAME" \
  --namespace kube-system --service-account karpenter --query 'associations[].associationId' --output text)"
if [[ -n "$association" ]]; then
  echo "already exists: $association"
else
  # Read the ARNs from the stack, so the list always matches the template version.
  policy_arns="$(aws cloudformation describe-stack-resources --stack-name "$stack" \
    --query "StackResources[?ResourceType=='AWS::IAM::ManagedPolicy'].PhysicalResourceId" --output text | tr -s '[:space:]' ',')"
  policy_arns="${policy_arns%,}"
  [[ -n "$policy_arns" ]] || fail "no controller policies found in stack $stack"
  eksctl create podidentityassociation --cluster "$CLUSTER_NAME" --region "$AWS_REGION" \
    --namespace kube-system --service-account-name karpenter --permission-policy-arns "$policy_arns"
fi

echo "==> access entry for the node role"
node_role_arn="$(aws iam get-role --role-name "$node_role" --query Role.Arn --output text)"
entry="$(aws eks list-access-entries --cluster-name "$CLUSTER_NAME" \
  --query "accessEntries[?@=='$node_role_arn']" --output text)"
if [[ -n "$entry" ]]; then
  entry_type="$(aws eks describe-access-entry --cluster-name "$CLUSTER_NAME" \
    --principal-arn "$node_role_arn" --query accessEntry.type --output text)"
  [[ "$entry_type" == EC2_LINUX ]] || fail "access entry for $node_role has type $entry_type, expected EC2_LINUX"
  echo "already exists"
else
  aws eks create-access-entry --cluster-name "$CLUSTER_NAME" --principal-arn "$node_role_arn" --type EC2_LINUX >/dev/null
fi

echo "==> EC2 Spot service-linked role"
spot_role="$(aws iam list-roles --path-prefix /aws-service-role/spot.amazonaws.com/ --query 'Roles[].RoleName' --output text)"
if [[ -n "$spot_role" ]]; then
  echo "already exists"
else
  aws iam create-service-linked-role --aws-service-name spot.amazonaws.com >/dev/null
fi

echo "AWS setup finished"
