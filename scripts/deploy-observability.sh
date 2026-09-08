#!/usr/bin/env bash
# Add an observability stack to the running local lab: OTel Collector -> LGTM
# (Loki/Tempo/Prometheus/Grafana). Opt-in and reversible — the base `make deploy`
# stays untouched.
#
#   scripts/deploy-observability.sh          # up (default)
#   scripts/deploy-observability.sh down     # remove it, unpatch Kafka metrics
#
# SAFETY: every kubectl call is pinned to the kind lab's context.
set -euo pipefail

NAMESPACE="${NAMESPACE:-kafka}"
CLUSTER="${CLUSTER:-kafka-lab}"
KCTX="kind-${CLUSTER}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OBS="$HERE/observability"
ACTION="${1:-up}"
kc() { kubectl --context "$KCTX" "$@"; }
log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }

METRICS_ON='{"spec":{"kafka":{"metricsConfig":{"type":"jmxPrometheusExporter","valueFrom":{"configMapKeyRef":{"name":"kafka-metrics","key":"kafka-metrics-config.yml"}}}}}}'
METRICS_OFF='{"spec":{"kafka":{"metricsConfig":null}}}'

command -v kubectl >/dev/null || { echo "missing dependency: kubectl" >&2; exit 1; }
kc cluster-info >/dev/null 2>&1 || { echo "kind cluster '$CLUSTER' unreachable — run 'make deploy' first." >&2; exit 1; }

if [[ "$ACTION" == "down" ]]; then
  log "removing the OTel Collector + LGTM backend"
  kc delete -f "$OBS/30-otel-collector.yaml" --ignore-not-found
  kc delete -f "$OBS/20-lgtm.yaml" --ignore-not-found
  log "disabling Kafka JMX metrics"
  kc -n "$NAMESPACE" patch kafka lab --type merge -p "$METRICS_OFF" 2>/dev/null || true
  kc delete -f "$OBS/10-kafka-metrics.yaml" --ignore-not-found
  kc delete -f "$OBS/00-namespace.yaml" --ignore-not-found
  log "observability stack removed. (Kafka will roll once to drop the metrics port.)"
  exit 0
fi

# --- up ---------------------------------------------------------------------
kc get kafka lab -n "$NAMESPACE" >/dev/null 2>&1 || {
  echo "lab Kafka not found in namespace '$NAMESPACE' — run 'make deploy' first." >&2; exit 1; }

log "creating the observability namespace + Kafka JMX metrics config"
kc apply -f "$OBS/00-namespace.yaml"
kc apply -f "$OBS/10-kafka-metrics.yaml"

log "enabling JMX Prometheus metrics on the Kafka brokers (triggers one rolling restart)"
kc -n "$NAMESPACE" patch kafka lab --type merge -p "$METRICS_ON"
sleep 8
kc -n "$NAMESPACE" wait kafka/lab --for=condition=Ready --timeout=300s

log "deploying the LGTM backend (Loki/Tempo/Prometheus/Grafana)"
kc apply -f "$OBS/20-lgtm.yaml"

log "deploying the OTel Collector"
kc apply -f "$OBS/30-otel-collector.yaml"

log "waiting for the observability pods to be ready (pulls images; give it a few minutes)"
kc -n observability rollout status deployment/lgtm --timeout=300s
kc -n observability rollout status deployment/otel-collector --timeout=300s

log "done. Observability is live."
echo "    Grafana:  kubectl --context $KCTX -n observability port-forward svc/lgtm 3000:3000"
echo "              then open http://localhost:3000  (anonymous admin — lab only)"
echo "    Send app traces/metrics to: otel-collector.observability.svc:4317 (OTLP gRPC)"
echo "    Verify the pipeline:        make obs-verify"
