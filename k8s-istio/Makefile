SHELL := /bin/bash
.SHELLFLAGS := -euo pipefail -c

include versions.env

# A separate kubeconfig: the lab can never touch another cluster.
export KUBECONFIG := $(CURDIR)/.kube/config
export ISTIO_OLD ISTIO_NEW GATEWAY_API_VERSION KIND_NODE_IMAGE

OLD_REV := $(subst .,-,$(ISTIO_OLD))
NEW_REV := $(subst .,-,$(ISTIO_NEW))
ADDONS := https://raw.githubusercontent.com/istio/istio/$(ISTIO_NEW)/samples/addons
APP ?= orders

.DEFAULT_GOAL := help
.NOTPARALLEL:
.PHONY: help up tools cluster certs install deploy test show-cert rotate-ca kiali traffic \
	upgrade rollback finish-upgrade ambient validate clean check-sidecar

help: ## List the targets
	@awk -F ':.*## ' '/^[a-z-]+:.*## / { printf "%-16s %s\n", $$1, $$2 }' Makefile

up: tools cluster certs install deploy ## Create the cluster, install Istio, deploy the services

tools: ## Download both istioctl versions into bin/
	scripts/tools.sh

cluster: ## Create the kind cluster
	@printf 'v0.33.0\n%s\n' "$$(kind version | awk '{ print $$2 }')" | sort -V -C || \
	{ echo "kind v0.33.0 or newer is required"; exit 1; }
	mkdir -p .kube
	kind create cluster --config kind/cluster.yaml --image "$(KIND_NODE_IMAGE)" --wait 3m

certs: ## Create the CA and the cacerts secret, before install
	scripts/certs.sh init

install: ## Install the old Istio version
	bin/istioctl-$(ISTIO_OLD) install -y \
	  --revision=$(OLD_REV) \
	  --set profile=minimal \
	  --set meshConfig.defaultConfig.proxyMetadata.SECRET_TTL=1h
	bin/istioctl-$(ISTIO_OLD) tag set mesh-stable --revision $(OLD_REV) --overwrite -y

deploy: ## Deploy the services and the policies
	kubectl apply -f manifests/base/
	kubectl rollout status deployment -n shop --timeout=5m
	kubectl rollout status deployment -n legacy --timeout=5m
	kubectl apply -f manifests/mtls/ -f manifests/authz/sidecar.yaml

test: ## Test mTLS and authorization
	scripts/test.sh

# Stop if the cluster runs in Ambient mode.
check-sidecar:
	@mode="$$(kubectl get namespace shop -o 'jsonpath={.metadata.labels.istio\.io/dataplane-mode}')" && \
	{ test "$$mode" != ambient || { echo "this target is for sidecar mode only, but the cluster runs in Ambient mode"; exit 1; }; }

show-cert: check-sidecar ## Print a workload certificate, APP=orders
	scripts/show-cert.sh $(APP)

rotate-ca: check-sidecar ## Replace the intermediate CA
	scripts/certs.sh rotate

kiali: ## Install Prometheus and Kiali, open the dashboard
	kubectl apply -f $(ADDONS)/prometheus.yaml -f $(ADDONS)/kiali.yaml
	kubectl rollout status deployment/prometheus deployment/kiali -n istio-system --timeout=5m
	bin/istioctl-$(ISTIO_NEW) dashboard kiali

traffic: ## Send test traffic until Ctrl+C
	while true; do scripts/test.sh || true; done

upgrade: check-sidecar ## Install the new version and move the workloads to it
	scripts/upgrade.sh start

rollback: check-sidecar ## Move the workloads back to the old version
	scripts/upgrade.sh rollback

finish-upgrade: check-sidecar ## Remove the old version
	scripts/upgrade.sh finish

ambient: ## Create a separate cluster in Ambient mode
	@clusters="$$(kind get clusters)" && if grep -qx k8s-istio <<<"$$clusters"; then \
	  echo "the kind cluster k8s-istio already exists, run \"make clean\" first"; exit 1; fi
	$(MAKE) tools cluster certs
	kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/$(GATEWAY_API_VERSION)/standard-install.yaml
	bin/istioctl-$(ISTIO_NEW) install -y --set profile=ambient
	kubectl apply -f manifests/base/
	kubectl label namespace shop istio.io/rev- istio.io/dataplane-mode=ambient istio.io/use-waypoint=waypoint
	kubectl rollout restart deployment -n shop
	kubectl rollout status deployment -n shop --timeout=5m
	kubectl rollout status deployment -n legacy --timeout=5m
	@containers="$$(kubectl get pods -n shop -o 'jsonpath={.items[*].spec.containers[*].name} {.items[*].spec.initContainers[*].name}')" && \
	if grep -qw istio-proxy <<<"$$containers"; then echo "a shop pod still has a sidecar"; exit 1; fi
	kubectl apply -f manifests/ambient/waypoint.yaml
	kubectl wait --for=condition=Programmed gateway/waypoint -n shop --timeout=3m
	kubectl apply -f manifests/mtls/strict.yaml -f manifests/authz/ambient.yaml
	scripts/test.sh

validate: ## Run static checks, no cluster needed
	scripts/validate.sh

clean: ## Delete the cluster, certs/ and .kube/
	kind delete cluster --name k8s-istio
	rm -rf certs .kube
