# 2. Configure — topics and users as resources, not tickets

The Topic Operator and User Operator turn the two things application teams
constantly ask for into self-service Kubernetes objects
(`manifests/03-topics.yaml`, `manifests/04-users.yaml`).

Two operational details that matter more than the YAML:

- **`operations`, not `operation`.** The singular
  `.spec.authorization.acls[].operation` field was deprecated and then removed.
  If you are upgrading from pre-0.49 and any `KafkaUser` still uses it, fix
  those resources before the CRD upgrade — this is the single most common
  upgrade failure.
- **Certificate lifecycle is automatic but not invisible.** For `type: tls`
  users, Strimzi generates a client certificate into a Secret and renews it on a
  schedule. Since 1.1.0 you can set `validityDays` / `renewalDays` per
  `KafkaUser`. Force a renewal during incident response with:

  ```bash
  kubectl annotate kafkauser orders-consumer strimzi.io/force-renew=true
  ```

Least privilege is the point: `orders-consumer` can Describe/Read exactly one
topic and one group. `mcp-triage` (used in [phase 6](06-triage-with-mcp.md)) can
only Describe — it cannot read message payloads or mutate anything.
