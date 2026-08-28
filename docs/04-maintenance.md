# 4. Maintenance — windows, drain cleaner, CA rotation, rebalancing

## Maintenance time windows

Certificate renewals and CA rotations trigger rolling restarts. Left alone they
happen whenever the operator decides — maybe during your peak. Confine them:

```yaml
spec:
  maintenanceTimeWindows:
    - "* * 2-4 * * ? *"   # 02:00–04:59 UTC daily
    - "* * * ? * SUN *"   # all day Sunday
```

These are **Quartz cron** expressions (six or seven fields, seconds first — not
Unix cron; this trips people up constantly). Strimzi defers restart-inducing
maintenance to these windows, but does **not** defer changes you make yourself.

## CA rotation

`renew-certificate` reissues leaf certs from the existing CA key (cheap, no
client trust-store update). `replace-key` generates a new CA key — the right
choice on suspected compromise, but every client must pick up the new CA cert.
Plan that one.

```bash
kubectl annotate secret prod-east-cluster-ca-cert strimzi.io/force-renew=true
# or, for a full key replacement:
kubectl annotate secret prod-east-cluster-ca strimzi.io/force-replace=true
```

## Node drains and Drain Cleaner

A `kubectl drain` evicts pods per PodDisruptionBudgets — but a PDB only knows
pod counts, not whether a broker's partitions are in sync. **Strimzi Drain
Cleaner** is an admission webhook that intercepts eviction of Kafka pods, denies
it, and annotates the pod for the operator to roll safely (checking ISR before
and after). Install it, set the Kafka PDB `maxUnavailable: 0`, and node
maintenance becomes a non-event:

```yaml
spec:
  kafka:
    template:
      podDisruptionBudget:
        maxUnavailable: 0
```

A PDB that permits zero disruption looks wrong the first time — that's the
point. It stops Kubernetes from evicting Kafka pods on its own and hands the
decision to the component that understands ISR.

## Rebalancing with Cruise Control

With `cruiseControl: {}` on the Kafka resource you get the `KafkaRebalance` CRD
(`manifests/05-rebalance.yaml`). The workflow is proposal-then-approve:

```bash
kubectl get kafkarebalance rebalance-after-scaleup -o yaml   # review .status.optimizationResult
kubectl annotate kafkarebalance rebalance-after-scaleup strimzi.io/rebalance=approve
# and if it's making things worse:
kubectl annotate kafkarebalance rebalance-after-scaleup strimzi.io/rebalance=stop
```

Read the optimization result before approving — it tells you how many partitions
move and how many bytes cross the network.

## The `pause-reconciliation` annotation

The most valuable annotation in the set and the least used:

```bash
kubectl annotate kafka prod-east strimzi.io/pause-reconciliation=true
```

When you are debugging at 3 a.m. and need the cluster to hold still while you
look at it, pausing the operator is the difference between a controlled
investigation and fighting a reconciliation loop. Remember to remove it.
