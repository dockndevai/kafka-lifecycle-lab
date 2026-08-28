# 3. Upgrade — the two-phase dance

Kafka version upgrades under Strimzi are two independent moves. Doing them in
one step is how people get stuck.

**Phase 1 — binaries.** Change `.spec.kafka.version` but leave
`metadataVersion` at the old value. The operator does a rolling restart, one
node at a time, waiting for each to rejoin and for partitions to return to full
ISR. Because `metadataVersion` is unchanged, you can roll back at any point by
reverting the version field.

```yaml
spec:
  kafka:
    version: 4.3.1          # was 4.2.1 — changed
    metadataVersion: 4.2-IV1  # unchanged, rollback still possible
```

**Phase 2 — metadata.** Once every node is on the new binary and stable, bump
`metadataVersion`. This is a **one-way door** — KRaft metadata versions do not
downgrade cleanly. Do it as a separate, deliberate change, ideally a day later.

```yaml
spec:
  kafka:
    version: 4.3.1
    metadataVersion: 4.3-IV0  # now upgraded — no going back
```

Operator upgrades follow the same discipline: upgrade the CRDs and the Cluster
Operator first, let it reconcile without changing anything, then start using new
fields.

Watch a rolling update actually happen:

```bash
kubectl get pods -l strimzi.io/cluster=prod-east -w
kubectl logs -n kafka deploy/strimzi-cluster-operator -f | grep -i "roll"
kubectl get kafka prod-east -o jsonpath='{.status.conditions}' | jq
```

If a rolling update stalls, it is almost always because rolling a node would
take a partition below `min.insync.replicas`. The fix is upstream in your topic
configuration, not in the operator.
