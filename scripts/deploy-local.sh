#!/usr/bin/env bash
# Spin up a local Kafka-on-Kubernetes lab: kind cluster + Strimzi + a tiny
# single-node Kafka. Idempotent — safe to re-run.
set -euo pipefail

NAMESPACE="${NAMESPACE:-kafka}"
CLUSTER="${CLUSTER:-kafka-lab}"
KAFKA_VERSION="${KAFKA_VERSION:-3.9.0}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
need() { command -v "$1" >/dev/null 2>&1 || { echo "missing dependency: $1" >&2; exit 1; }; }

need kubectl
need kind

# 1. kind cluster ------------------------------------------------------------
if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  log "kind cluster '$CLUSTER' already exists"
else
  log "creating kind cluster '$CLUSTER'"
  kind create cluster --config "$HERE/local/kind-config.yaml"
fi
kubectl cluster-info --context "kind-$CLUSTER" >/dev/null

# 2. Strimzi operator --------------------------------------------------------
log "creating namespace '$NAMESPACE'"
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

log "installing the latest Strimzi operator (scoped to '$NAMESPACE')"
kubectl apply -f "https://strimzi.io/install/latest?namespace=${NAMESPACE}" -n "$NAMESPACE"

log "waiting for the Cluster Operator to become available"
kubectl -n "$NAMESPACE" rollout status deployment/strimzi-cluster-operator --timeout=300s

# 3. Kafka -------------------------------------------------------------------
log "deploying single-node Kafka '${KAFKA_VERSION}'"
KAFKA_VERSION="$KAFKA_VERSION" envsubst < "$HERE/local/kafka-local.yaml" | kubectl apply -f -

log "waiting for the Kafka cluster to be ready (this pulls images; give it a few minutes)"
if ! kubectl -n "$NAMESPACE" wait kafka/lab --for=condition=Ready --timeout=600s; then
  echo
  echo "Kafka did not become Ready. Most common cause: the Kafka version '${KAFKA_VERSION}'"
  echo "is not supported by the installed operator. Check what it supports:"
  echo "    make versions"
  echo "then re-run, e.g.:  KAFKA_VERSION=3.8.0 make deploy"
  echo
  kubectl -n "$NAMESPACE" get kafka lab -o yaml | grep -A20 'status:' || true
  exit 1
fi

log "done. Kafka is ready in namespace '$NAMESPACE'."
echo "    bootstrap (in-cluster): lab-kafka-bootstrap.${NAMESPACE}.svc:9092"
echo "    smoke test:             make smoke"
