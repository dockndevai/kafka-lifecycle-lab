#!/usr/bin/env bash
# Produce a few messages and consume them back, to prove the cluster works.
set -euo pipefail

NAMESPACE="${NAMESPACE:-kafka}"
TOPIC="${TOPIC:-orders-v2}"
BOOTSTRAP="lab-kafka-bootstrap.${NAMESPACE}.svc:9092"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }

# Find a Kafka broker pod to borrow the CLI tools from.
POD="$(kubectl -n "$NAMESPACE" get pods -l strimzi.io/broker-role=true -o name 2>/dev/null | head -1)"
[ -z "$POD" ] && POD="$(kubectl -n "$NAMESPACE" get pods -l strimzi.io/name=lab-kafka -o name | head -1)"
[ -z "$POD" ] && { echo "no Kafka broker pod found in namespace '$NAMESPACE'"; exit 1; }
log "using $POD"

log "producing 5 messages to '$TOPIC'"
kubectl -n "$NAMESPACE" exec -i "$POD" -c kafka -- bash -c \
  "printf 'order-1\norder-2\norder-3\norder-4\norder-5\n' | \
   bin/kafka-console-producer.sh --bootstrap-server $BOOTSTRAP --topic $TOPIC"

log "consuming them back"
kubectl -n "$NAMESPACE" exec -i "$POD" -c kafka -- \
  bin/kafka-console-consumer.sh --bootstrap-server "$BOOTSTRAP" --topic "$TOPIC" \
  --from-beginning --max-messages 5 --timeout-ms 15000

log "consumer group lag (there should be a group once you run a real consumer):"
kubectl -n "$NAMESPACE" exec -i "$POD" -c kafka -- \
  bin/kafka-consumer-groups.sh --bootstrap-server "$BOOTSTRAP" --list || true

log "smoke test passed."
