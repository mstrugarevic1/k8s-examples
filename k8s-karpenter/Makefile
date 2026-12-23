SHELL := /bin/bash
.SHELLFLAGS := -euo pipefail -c

CLUSTER_NAME ?=
NODE_GROUP ?=

export CLUSTER_NAME NODE_GROUP

.PHONY: aws-setup check-context install apply test verify validate clean

aws-setup:
	scripts/setup-aws.sh

# Stop if kubectl points to a different cluster than CLUSTER_NAME.
check-context:
	@test -n "$(CLUSTER_NAME)" || { echo "set CLUSTER_NAME=<cluster>"; exit 1; }
	@endpoint="$$(aws eks describe-cluster --name "$(CLUSTER_NAME)" --query cluster.endpoint --output text)"; \
	test "$$(kubectl config view --minify -o 'jsonpath={.clusters[0].cluster.server}')" = "$$endpoint" || \
	{ echo "the current kubectl context does not point to $(CLUSTER_NAME)"; exit 1; }

install: check-context
	scripts/install.sh

apply: check-context
	sed 's/CLUSTER_NAME/$(CLUSTER_NAME)/g' manifests/ec2nodeclass.yaml manifests/nodepool.yaml | kubectl apply -f -

test: check-context
	kubectl apply -f examples/scale-test.yaml
	kubectl -n default rollout status deployment/karpenter-scale-test --timeout=5m
	kubectl get nodeclaims

verify: check-context
	scripts/verify.sh

validate:
	scripts/validate.sh

clean:
	scripts/cleanup.sh
