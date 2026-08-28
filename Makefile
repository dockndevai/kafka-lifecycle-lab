NS ?= kafka
CLUSTER ?= kafka-lab
KCTX := kind-$(CLUSTER)
KC := kubectl --context $(KCTX)
SHELL := /bin/bash

.DEFAULT_GOAL := help

.PHONY: help deploy up smoke status versions topics dr clean destroy

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
	  awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

deploy: ## Create kind cluster + Strimzi + a local single-node Kafka
	./scripts/deploy-local.sh

up: deploy ## Alias for `deploy`

smoke: ## Produce and consume a few messages to prove it works
	./scripts/smoke-test.sh

status: ## Show cluster status (local kind lab)
	$(KC) -n $(NS) get kafka,kafkanodepool,kafkatopic,pods

versions: ## List the Kafka versions the installed operator supports
	@echo "Kafka versions supported by the running Strimzi operator:"
	@$(KC) -n $(NS) get deploy strimzi-cluster-operator \
	  -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="STRIMZI_KAFKA_IMAGES")].value}' \
	  2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+=' | tr -d '=' | sort -uV | sed 's/^/  - /' \
	  || echo "  (operator not found — run 'make deploy' first)"

topics: ## Apply the production-style topic/user examples (needs your own 'prod-east' cluster)
	@echo "NOTE: applies to your CURRENT kubectl context, not the kind lab."
	kubectl apply -f manifests/03-topics.yaml -f manifests/04-users.yaml

dr: ## Print DR notes (MirrorMaker 2 needs a second cluster)
	@echo "MirrorMaker 2 replicates between two clusters. See docs/05-disaster-recovery.md"
	@echo "and manifests/dr/01-mirrormaker2.yaml. It is not runnable on the single-node lab."

clean: ## Delete the Kafka cluster (keeps the kind cluster + operator)
	$(KC) -n $(NS) delete -f local/kafka-local.yaml --ignore-not-found || true

destroy: ## Delete the whole kind cluster
	kind delete cluster --name $(CLUSTER)
