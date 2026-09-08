# kafka-lifecycle-lab

A runnable, reproducible lab for operating **Apache Kafka on Kubernetes with
Strimzi** — the *lifecycle way*. Spin up a cluster locally in a few minutes,
then use the same manifests and runbooks as a production reference for
provisioning, upgrades, disaster recovery, and **agent-assisted triage** via
[mcp-kafka](https://github.com/dockndevai/mcp-kafka).

Companion code to the write-up *"Running Kafka on Kubernetes the Lifecycle Way"*
on [dockndev.medium.com](https://dockndev.medium.com).

> **Why lifecycle-centric?** Operators don't eliminate operational work — they
> move it somewhere it can be reviewed, versioned, and repeated. A rolling
> upgrade becomes a two-line diff; adding capacity becomes a `replicas` change;
> a node drain becomes a webhook decision rather than a pager.

---

## What's inside

A Kafka cluster's lifecycle has roughly six phases, and this repo has a
first-class answer for each:

| Phase | What it covers | Files |
|-------|----------------|-------|
| **Provision** | Node pools as the unit of capacity | [`docs/01`](docs/01-provision.md), `manifests/01`, `02` |
| **Configure** | Topics & users as resources, not tickets | [`docs/02`](docs/02-configure.md), `manifests/03`, `04` |
| **Upgrade** | The two-phase version/metadata dance | [`docs/03`](docs/03-upgrade.md) |
| **Protect** | Maintenance windows, Drain Cleaner, CA rotation | [`docs/04`](docs/04-maintenance.md) |
| **Recover (DR)** | MirrorMaker 2, failover runbook | [`docs/05`](docs/05-disaster-recovery.md), `manifests/dr/` |
| **Observe & triage** | OTel pipeline (metrics·logs·traces) + read-only MCP triage | [`docs/06`](docs/06-triage-with-mcp.md), [`07`](docs/07-observability.md), `observability/`, `samples/mcp/` |

```
.
├── local/          # laptop-sized lab: kind cluster + single-node Kafka
├── manifests/      # production-shaped reference manifests (v1 API)
│   └── dr/         # MirrorMaker 2 for cross-region DR
├── observability/  # OTel Collector + LGTM (Loki/Tempo/Prometheus/Grafana)
├── scripts/        # deploy-local.sh, smoke-test.sh, deploy-observability.sh
├── samples/mcp/    # mcp-kafka config for Claude Code / Desktop / local
├── docs/           # one guide per lifecycle phase + troubleshooting
└── Makefile        # deploy | smoke | observability | grafana | status | clean | ...
```

---

## Prerequisites

- [`kubectl`](https://kubernetes.io/docs/tasks/tools/)
- [`kind`](https://kind.sigs.k8s.io/) (local Kubernetes in Docker) and a running Docker/Podman
- `bash`, `curl`, `envsubst` (from `gettext`)

No cloud account, no existing cluster. Already have a cluster? Skip kind and
point `kubectl` at it (see [Run on any cluster](#run-on-any-cluster)).

---

## Quickstart (local)

```bash
git clone https://github.com/dockndevai/kafka-lifecycle-lab
cd kafka-lifecycle-lab

make deploy      # kind cluster + latest Strimzi + a single-node Kafka
make smoke       # produce 5 messages and consume them back
make status      # see the Kafka, node pool, topic, and pods
```

`make deploy` is idempotent. When it finishes you have a `lab` Kafka cluster in
the `kafka` namespace, reachable in-cluster at
`lab-kafka-bootstrap.kafka.svc:9092`.

Tear it down when you're done:

```bash
make clean       # delete the Kafka cluster, keep kind + the operator
make destroy     # delete the whole kind cluster
```

### If Kafka won't start

Almost always a Kafka-version mismatch with whatever Strimzi version got
installed. List what the operator supports and re-run:

```bash
make versions
KAFKA_VERSION=4.2.1 make deploy   # use a version from the list above
```

More in [`docs/troubleshooting.md`](docs/troubleshooting.md).

---

## Observe it — metrics, logs, and traces

Add an OpenTelemetry pipeline that routes **all three signals through one
Collector** into a single store (Grafana + Loki + Tempo + Prometheus):

```bash
make observability   # OTel Collector + LGTM backend (opt-in, reversible)
make obs-verify      # prove metrics, logs, and traces all land in the store
make grafana         # open Grafana at http://localhost:3000
```

Metrics come from two sources — the Kafka **admin protocol** (broker/topic/
**consumer-group lag**) and the brokers' **JMX exporter** — while logs are tailed
off the node and traces arrive over OTLP. Because backends live only in the
Collector's exporters, swapping Loki for ELK or Tempo for Jaeger is a few lines
and re-instruments nothing. Details and the production split (DaemonSet + gateway,
real storage) are in [`docs/07`](docs/07-observability.md). `make obs-down`
removes it and leaves the base lab untouched.

## Triage it with an AI agent (MCP)

Once the lab is up, give a read-only agent a window into the cluster:

```bash
# expose the bootstrap to your host
kubectl -n kafka port-forward svc/lab-kafka-bootstrap 9092:9092

# register the server with Claude Code
claude mcp add kafka-lab \
  -e KAFKA_BROKERS="localhost:9092" \
  -e KAFKA_MODE="read-only" \
  -- npx -y @dockndevai/mcp-kafka
```

Now ask it things like *"which consumer group has the most lag, and is it spread
across partitions or concentrated?"* The server
[starts read-only](docs/06-triage-with-mcp.md) — tools above the configured mode
are never registered, so no prompt can invoke them. Configs for Claude Desktop,
Cursor, and production SCRAM/TLS are in [`samples/mcp/`](samples/mcp/).

---

## Run on any cluster

The local lab targets a single laptop node. For a real cluster, use the
production-shaped manifests instead:

```bash
kubectl create namespace kafka-east
kubectl apply -n kafka-east -f manifests/01-node-pools.yaml
kubectl apply -n kafka-east -f manifests/02-kafka.yaml
kubectl apply -n kafka-east -f manifests/03-topics.yaml -f manifests/04-users.yaml
```

These assume a `fast-ssd` StorageClass, multiple availability zones, and enough
capacity for 3 controllers + 6 brokers. Adjust `resources`, `storage.class`,
and `replicas` to your environment. Walk the reasoning in the
[phase docs](docs/01-provision.md).

---

## Versions & compatibility

⚠️ **Read this before you copy manifests.**

- The **production reference** in `manifests/` uses the **`kafka.strimzi.io/v1`**
  API (Strimzi ≥ 1.0), matching the article. In v1, **node pools are the only
  way to define brokers** — `.spec.kafka.replicas` / `.spec.kafka.storage` are
  gone — and several MirrorMaker 2 fields changed. If you're coming from 0.4x,
  run the v1 API Conversion Tool against your manifests **before** upgrading the
  CRDs; converting afterward is not an option.
- The **local lab** in `local/` also uses **`v1`** — current Strimzi is v1-only
  (v1beta2 has been removed). It's a single combined controller+broker node pool
  under KRaft, sized for a laptop.
- `make deploy` installs the **latest** Strimzi operator and defaults
  `KAFKA_VERSION` to a supported release. If it ever rejects the version, run
  `make versions` and set `KAFKA_VERSION` to one from the list.

> Verified end-to-end on kind with **Strimzi 1.2.0** (Kafka 4.2.0–4.3.1, v1 API).

---

## Related

- **[mcp-kafka](https://github.com/dockndevai/mcp-kafka)** — the MCP server used
  in phase 6 (monitor & manage Kafka with security modes).
- **[mcp-kubernetes](https://github.com/dockndevai/mcp-kubernetes)** — same idea
  for the cluster itself.
- **[spring-llm-gateway](https://github.com/dockndevai/spring-llm-gateway)** —
  the LLM gateway from a sibling write-up.

## License

[MIT](LICENSE) © dockndev
