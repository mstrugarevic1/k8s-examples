#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source versions.env

for command in helm kubeconform ruby shellcheck; do
  command -v "$command" >/dev/null || { echo "missing required tool: $command" >&2; exit 1; }
done

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/karpenter-validate.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

echo "==> shell scripts"
bash -n scripts/*.sh
shellcheck scripts/*.sh

echo "==> chart $KARPENTER_VERSION"
helm pull oci://public.ecr.aws/karpenter/karpenter --version "$KARPENTER_VERSION" --untar --untardir "$work_dir"
helm template karpenter "$work_dir/karpenter" --namespace kube-system -f values/karpenter.yaml \
  --set-string settings.clusterName=example --set-string settings.interruptionQueue=example >"$work_dir/rendered.yaml"

echo "==> manifests against the CRDs in the chart"
ruby -ryaml -rjson - "$work_dir" <<'RUBY'
# Reject unknown fields, as the API server does with strict validation.
def close(node)
  case node
  when Hash
    node["additionalProperties"] = false if node["properties"].is_a?(Hash) && !node.key?("additionalProperties")
    node.each_value { |value| close(value) }
  when Array
    node.each { |value| close(value) }
  end
end

dir = ARGV.fetch(0)
Dir.glob("#{dir}/karpenter/crds/*.yaml").each do |path|
  crd = YAML.load_file(path)
  crd["spec"]["versions"].each do |version|
    schema = version["schema"]["openAPIV3Schema"]
    close(schema)
    File.write("#{dir}/#{crd["spec"]["names"]["kind"].downcase}_#{version["name"]}.json", JSON.dump(schema))
  end
end
RUBY
kubeconform -strict -summary -schema-location default \
  -schema-location "$work_dir/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json" \
  "$work_dir/rendered.yaml" manifests examples

echo "==> guardrails"
grep -qE 'alias: al2023@v[0-9]{8}$' manifests/ec2nodeclass.yaml || { echo "the AMI alias must be pinned" >&2; exit 1; }
if grep -rInE '(^|[^0-9])[0-9]{12}([^0-9]|$)' .; then
  echo "possible AWS account ID found" >&2
  exit 1
fi

echo "validation passed"
