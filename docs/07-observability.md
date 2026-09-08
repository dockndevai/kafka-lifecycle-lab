# 7. Observe — one pipeline for metrics, logs, and traces

Phase 6 gave an agent read-only *reach* into the cluster. This phase gives you
the *signals* it reasons over — and gives you the same picture on a dashboard.
The design goal is one seam, not three: every signal flows through a single
**OpenTelemetry Collector** and lands in one store you can query together.

```
Kafka (Strimzi)                     ┌────────────────────────┐
  ├─ JMX→Prometheus :9404 ──scrape──┤                        │  OTLP   ┌──────────────┐
  └─ admin API :9092 ──kafkametrics─┤   OTel Collector       ├────────►│  LGTM store  │
node /var/log/pods ─────filelog─────┤   metrics·logs·traces  │  :4317  │ Loki·Tempo·  │
your apps ────────OTLP :4317/4318──►┤                        │         │ Prom·Grafana │
                                    └────────────────────────┘         └──────────────┘
```

Everything is opt-in and reversible — it never changes the base lab:

```bash
make deploy          # the lab from phase 1 (if not already up)
make smoke           # generate some traffic to see
make observability   # add the Collector + LGTM backend
make obs-verify      # prove all three signals reach the store
make grafana         # open http://localhost:3000
```

`make obs-down` removes it all and unpatches the brokers.

## The Collector is the only integration point

The value of routing through one Collector is that instrumentation never names a
backend. Apps and Strimzi components speak OTLP to
`otel-collector.observability.svc:4317`; swapping Loki for Elasticsearch, or
Tempo for Jaeger, is a change to *one exporter* in
[`observability/30-otel-collector.yaml`](../observability/30-otel-collector.yaml)
— nothing re-instruments. Three receivers feed three pipelines:

- **Metrics — two sources, deliberately.**
  - `kafkametrics` talks the Kafka **admin protocol** and produces the numbers
    you page on: broker count, partition counts, and **consumer-group lag** —
    the same lag the phase-6 agent describes. No JMX required.
  - `prometheus` scrapes the brokers' **JMX exporter** on `:9404` (enabled by
    pointing `Kafka.spec.kafka.metricsConfig` at
    [`observability/10-kafka-metrics.yaml`](../observability/10-kafka-metrics.yaml)),
    giving JVM/request-level internals the admin API can't see.
- **Logs.** `filelog` tails the Kafka namespace's container logs off the node
  and ships them to Loki, labelled by pod and namespace, so a metric spike and
  the log line behind it sit in the same window.
- **Traces.** `otlp` accepts spans from anything you instrument. Point a client
  (or a Strimzi Kafka Connect with `spec.tracing.type: opentelemetry`) at the
  Collector and a produce→consume path becomes one waterfall in Tempo.

## Why the LGTM image, and where it stops being enough

The backend is Grafana's all-in-one **`otel-lgtm`** image: Loki, Tempo,
Prometheus and a pre-wired Grafana behind one OTLP endpoint. It's ideal for a
lab — one pod, one pull — and dishonest for production. It is **one replica with
`emptyDir` storage and anonymous admin**: restart the pod and the history is
gone, and anyone who can reach it is an admin.

For real clusters, keep this exact Collector topology but change two things:

1. **Split the Collector.** Logs belong on a per-node **DaemonSet** (each node
   tails its own `/var/log/pods`); metrics and traces belong on a **gateway
   Deployment** you can scale independently. This single-Deployment-with-hostPath
   shortcut only works because the lab has one node.
2. **Run real backends.** Loki, Tempo, and Prometheus (or Mimir) as their own
   deployments with persistent volumes, retention, and auth — or managed
   equivalents. The Collector config barely changes; only the exporter endpoints
   do.

## Swapping the store (ELK, Jaeger, …)

Because backends live only in exporters, alternatives are a few lines:

- **Elasticsearch/Kibana** instead of Loki — add the `elasticsearch` exporter and
  route the `logs` pipeline to it.
- **Jaeger** instead of Tempo — Jaeger ingests OTLP directly; point the `traces`
  exporter at it.
- **Any Prometheus-remote-write** target — add `prometheusremotewrite` and route
  `metrics`.

Receivers, processors, and your instrumentation don't move. That's the whole
point of putting a Collector in the middle.

## Verifying it yourself

`make obs-verify` ([`scripts/verify-observability.sh`](../scripts/verify-observability.sh))
does what you'd do by hand: queries Prometheus for `kafka_brokers` and a JMX
metric, queries Loki for `{k8s_namespace_name="kafka"}`, then pushes a test span
through the Collector and reads it back from Tempo. In Grafana, the **Explore**
view with the Loki, Tempo, and Prometheus datasources lets you pivot between all
three by hand.
