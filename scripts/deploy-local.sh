#!/usr/bin/env bash
# Spin up a local Kafka-on-Kubernetes lab: kind cluster + Strimzi + a tiny
# single-node Kafka. Idempotent — safe to re-run.
#
# SAFETY: every kubectl call is pinned to the kind cluster's context, so this
# never touches whatever cluster your kubeconfig currently points at.
set -euo pipefail

NAMESPACE="${NAMESPACE:-kafka}"
CLUSTER="${CLUSTER:-kafka-lab}"
KAFKA_VERSION="${KAFKA_VERSION:-4.3.1}"
KCTX="kind-${CLUSTER}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
kc() { kubectl --context "$KCTX" "$@"; }

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
need() { command -v "$1" >/dev/null 2>&1 || { echo "missing dependency: $1" >&2; exit 1; }; }

need kubectl
need kind
need envsubst

# 1. kind cluster ------------------------------------------------------------
if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  log "kind cluster '$CLUSTER' already exists"
else
  log "creating kind cluster '$CLUSTER'"
  kind create cluster --config "$HERE/local/kind-config.yaml"
fi
kc cluster-info >/dev/null

# 2. Strimzi operator --------------------------------------------------------
log "creating namespace '$NAMESPACE'"
kc create namespace "$NAMESPACE" --dry-run=client -o yaml | kc apply -f -

log "installing the latest Strimzi operator (scoped to '$NAMESPACE')"
curl -sSL "https://strimzi.io/install/latest?namespace=${NAMESPACE}" | kc apply -n "$NAMESPACE" -f -

log "waiting for the Cluster Operator to become available"
kc -n "$NAMESPACE" rollout status deployment/strimzi-cluster-operator --timeout=300s

# 3. Kafka -------------------------------------------------------------------
log "deploying single-node Kafka '${KAFKA_VERSION}'"
KAFKA_VERSION="$KAFKA_VERSION" envsubst < "$HERE/local/kafka-local.yaml" | kc apply -f -

log "waiting for the Kafka cluster to be ready (this pulls images; give it a few minutes)"
if ! kc -n "$NAMESPACE" wait kafka/lab --for=condition=Ready --timeout=600s; then
  echo
  echo "Kafka did not become Ready. Most common cause: the Kafka version '${KAFKA_VERSION}'"
  echo "is not supported by the installed operator. Check what it supports:"
  echo "    make versions"
  echo "then re-run, e.g.:  KAFKA_VERSION=4.2.1 make deploy"
  echo
  kc -n "$NAMESPACE" get kafka lab -o yaml | grep -A20 'status:' || true
  exit 1
fi

log "done. Kafka is ready in namespace '$NAMESPACE' on context '$KCTX'."
echo "    bootstrap (in-cluster): lab-kafka-bootstrap.${NAMESPACE}.svc:9092"
echo "    smoke test:             make smoke"
