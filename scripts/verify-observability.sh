#!/usr/bin/env bash
# Prove the three signals reach the store: query the LGTM backend for Kafka
# metrics and logs, push a test trace through the Collector, then read it back
# from Tempo. Run after `make observability` (give it ~60s to collect first).
set -euo pipefail

CLUSTER="${CLUSTER:-kafka-lab}"
KCTX="kind-${CLUSTER}"
kc() { kubectl --context "$KCTX" "$@"; }
log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
ok() { printf '\033[1;32m  ok\033[0m %s\n' "$*"; }
bad() { printf '\033[1;31m  !!\033[0m %s\n' "$*"; FAIL=1; }
FAIL=0

POD="$(kc -n observability get pod -l app=lgtm -o jsonpath='{.items[0].metadata.name}')"
# curl runs from inside the LGTM pod: localhost hits its own backends, and the
# Collector is reachable by service DNS.
q() { kc -n observability exec "$POD" -- curl -sS -m 10 "$@"; }

log "metrics — Kafka broker count in Prometheus (kafkametrics receiver)"
if q "http://localhost:9090/api/v1/query?query=kafka_brokers" | grep -q '"value"'; then
  ok "kafka_brokers present"
else bad "kafka_brokers not found in Prometheus"; fi

log "metrics — JMX partition count in Prometheus (prometheus receiver -> :9404)"
if q "http://localhost:9090/api/v1/query?query=kafka_server_replicamanager_partitioncount" | grep -q '"value"'; then
  ok "JMX broker metric present"
else bad "JMX metric not found (broker may still be rolling)"; fi

log "logs — Kafka namespace logs in Loki (filelog receiver)"
START="$(( $(date +%s) - 900 ))000000000"
if q "http://localhost:3100/loki/api/v1/query_range" \
     --data-urlencode 'query={k8s_namespace_name="kafka"}' \
     --data-urlencode "start=${START}" --data-urlencode 'limit=1' -G \
     | grep -q '"values"'; then
  ok "Kafka logs flowing to Loki"
else bad "no Kafka logs in Loki yet"; fi

log "traces — push a test span through the Collector, read it back from Tempo"
TID="$(head -c16 /dev/urandom | xxd -p)"; SID="$(head -c8 /dev/urandom | xxd -p)"
NOW="$(( $(date +%s) * 1000000000 ))"
read -r -d '' SPAN <<JSON || true
{"resourceSpans":[{"resource":{"attributes":[{"key":"service.name","value":{"stringValue":"obs-verify"}}]},
"scopeSpans":[{"spans":[{"traceId":"${TID}","spanId":"${SID}","name":"verify-span",
"kind":2,"startTimeUnixNano":"${NOW}","endTimeUnixNano":"${NOW}"}]}]}]}
JSON
q -X POST "http://otel-collector.observability.svc:4318/v1/traces" \
  -H 'Content-Type: application/json' -d "$SPAN" >/dev/null
# Tempo takes a few seconds to make a freshly-ingested trace queryable, and
# returns OTLP JSON (IDs are base64, not hex) — so match on the span payload,
# and on our service.name, rather than the hex id.
TRACE_OK=0
for _ in 1 2 3 4 5 6; do
  sleep 5
  if q "http://localhost:3200/api/traces/${TID}" 2>/dev/null \
     | grep -qE '"(batches|resourceSpans)"|obs-verify'; then TRACE_OK=1; break; fi
done
if [[ "$TRACE_OK" == "1" ]]; then
  ok "trace round-tripped through Collector -> Tempo"
else bad "test trace not found in Tempo"; fi

echo
if [[ "$FAIL" == "0" ]]; then
  printf '\033[1;32m==> observability verify passed (metrics + logs + traces).\033[0m\n'
else
  printf '\033[1;31m==> some checks failed — see above (metrics/logs can lag ~60s after deploy).\033[0m\n'; exit 1
fi
