# Adding mcp-kafka to Claude Code

## Local lab (read-only, no auth)

First expose the bootstrap service:

```bash
kubectl -n kafka port-forward svc/lab-kafka-bootstrap 9092:9092
```

Then register the server:

```bash
claude mcp add kafka-lab \
  -e KAFKA_BROKERS="localhost:9092" \
  -e KAFKA_MODE="read-only" \
  -e KAFKA_AUDIT_LOG="true" \
  -- npx -y @dockndevai/mcp-kafka
```

## Production (read-only, SCRAM over TLS)

```bash
claude mcp add kafka \
  -e KAFKA_BROKERS="prod-east-kafka-bootstrap.kafka-east.svc:9093" \
  -e KAFKA_MODE="read-only" \
  -e KAFKA_SSL="true" \
  -e KAFKA_SASL_MECHANISM="scram-sha-512" \
  -e KAFKA_SASL_USERNAME="mcp-triage" \
  -e KAFKA_SASL_PASSWORD="$KAFKA_MCP_PASSWORD" \
  -- npx -y @dockndevai/mcp-kafka
```

Pull `KAFKA_MCP_PASSWORD` from your secret manager into the environment — never
write it to a config file. The password lives in the `mcp-triage` KafkaUser
Secret that Strimzi generates.

Confirm the connection by asking the agent to list its Kafka tools. On startup
the server logs to stderr:

```
[kafka-mcp] Starting in 'read-only' mode. N tools enabled: …
```

## Two clusters, two servers

Register the DR cluster as a second entry (`kafka-prod-west` → the west
bootstrap). That is what makes cross-cluster triage possible in one
conversation — the agent can compare the same consumer group's position on both
sides and tell you your actual RPO right now.

Full per-client instructions (VS Code Agent mode, Codex CLI, etc.) and the
complete flag reference live in the
[mcp-kafka](https://github.com/dockndevai/mcp-kafka) repo.
