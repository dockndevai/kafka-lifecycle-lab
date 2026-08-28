# 6. Triage — putting Kafka inside your agent's reach

Your dashboards show consumer lag. They do not show which topic that group
reads, what its retention is, whether partitions are evenly distributed, or
whether the same group is lagging on the DR cluster too. Answering an incident
question means moving between Grafana, `kafka-consumer-groups.sh`,
`kubectl describe`, and someone's memory.

[**mcp-kafka**](https://github.com/dockndevai/mcp-kafka)
(`@dockndevai/mcp-kafka` on npm) closes that gap: it gives an agent structured,
permissioned access to the cluster's admin API.

## The security model comes first

Connecting an agent to a production cluster is a decision with a blast radius.
mcp-kafka is built so an LLM asked to do something stupid can't:

- **Starts read-only.** Tools above the configured mode are never registered —
  they don't exist in the tool list and can't be invoked by any prompt
  manipulation. Capability is removed, not guarded.
- `KAFKA_TOPIC_ALLOWLIST`, `KAFKA_PROTECT_INTERNAL_TOPICS`,
  `KAFKA_PROTECTED_TOPICS` scope what's in reach.
- Deletes require **both** `admin` mode **and** `KAFKA_ALLOW_DELETE=true` — two
  deliberate decisions.
- `KAFKA_DRY_RUN=true` validates and logs intent without touching the cluster.
- `KAFKA_AUDIT_LOG=true` emits a JSON line per guarded operation.

**Practical policy: run production in `read-only`, permanently.** Triage is a
read activity. Let the agent tell you `orders-processor` is 4.2M messages behind
on partitions 7 and 11 while the other 22 are at zero — then *you* decide what
to do, in your change process. Keep `read-write` for staging.

## Wiring it up

The server connects as an ordinary Kafka client. Give it the least-privilege
`mcp-triage` `KafkaUser` from `manifests/04-users.yaml` (Describe-only at the
broker level) and run mcp-kafka in `read-only` mode. Two independent layers both
have to fail before anything can be written.

Config samples: [`samples/mcp/`](../samples/mcp/) — `local.json`,
`claude-desktop.json`, and `claude-code.md`.

## Local lab access

The local Kafka only exposes an internal listener. Port-forward the bootstrap:

```bash
kubectl -n kafka port-forward svc/lab-kafka-bootstrap 9092:9092
```

`describe`/`list` metadata calls work through the bootstrap. If a tool needs to
reach individual brokers and fails from your host, add an external listener
(nodeport) so advertised addresses resolve — the internal-only listener
advertises cluster DNS names that your laptop can't reach.

## Triage patterns that work

- **Lag localisation** — "Which consumer groups have the most lag, and is it
  spread across all partitions or concentrated?" `describe_consumer_group`
  returns per-partition lag, so the agent distinguishes an undersized fleet from
  a hot key or one dead consumer.
- **Configuration drift** — "Compare the config of every `orders.*` topic on
  prod-east vs prod-west." Retention mismatches between primary and DR are a
  classic silent failure.
- **Replication health** — "Show topic offsets for `payments.transactions` on
  both clusters and compute the difference." That difference, in messages, is
  your current RPO.

The consistent shape: the agent gathers and correlates; the human decides and
acts. Read-only mode enforces that division rather than trusting it.

## Where this meets Strimzi

- **Strimzi owns state.** Every mutation is a declarative change to a CR,
  reviewed in Git, applied by the operator.
- **MCP owns questions.** Read-only access to live runtime state the CRs can't
  express.

Do **not** let the agent mutate Kafka directly in production — the next
reconciliation may quietly revert it, or worse, won't, and now your Git repo is
lying to you.
