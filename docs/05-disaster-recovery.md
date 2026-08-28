# 5. Disaster recovery with MirrorMaker 2

MirrorMaker 2 is a Kafka Connect application that replicates topics, consumer
group offsets, and ACLs between clusters. It is **asynchronous** — there is no
synchronous cross-region replication in open-source Kafka, so your RPO is
bounded by replication lag, not by zero.

Be precise in your DR plan:

- **RPO ≈ current MM2 lag** at the moment of failure. Measure it, don't assume.
- **RTO** = time to repoint producers/consumers plus offset translation.
- **Offsets are translated, not identical.** MM2's `MirrorCheckpointConnector`
  maintains the mapping.
- **Failback is harder than failover.**

Deploy `manifests/dr/01-mirrormaker2.yaml` in the **target** cluster's namespace
— pull, don't push. Configuration choices that matter:

- `offset-syncs.topic.location: target` — MM2 only needs READ access to the
  source, and the sync data survives if the source is gone. Set identically on
  both connectors or offset translation silently breaks.
- `sync.group.offsets.enabled: "true"` — the flag that makes failover practical.
  Without it, consumer groups arrive on the DR cluster with no offsets and reset
  to `auto.offset.reset` (replaying a week of data or skipping to the end).
- **Explicit `topicsPattern`** — `.*` is convenient in a demo and wasteful in
  production; you pay cross-region egress for every byte.
- `replicas: 3` — MM2 is a Connect cluster; a single replica is a single point
  of failure in your DR path.

## Topic naming

By default MM2 prefixes mirrored topics with the source alias
(`orders` → `east.orders`), which prevents loops in bidirectional setups. For
active-passive DR that is annoying: consumers must know to read `east.orders`
after failover. `IdentityReplicationPolicy` keeps names identical, making
failover a pure bootstrap-server change — but you lose loop protection, so use
it only in strictly one-directional topologies.

## The failover runbook

A decision plus five mechanical steps. Write it down before you need it.

1. **Decision:** is the source actually gone, or is this a network partition?
   Failing over during a partition risks split-brain. Require a named
   decision-maker.
2. **Stop the bleeding** — stop producers to the source if it's reachable.
3. **Let MM2 drain** — if the source is alive, wait for lag to reach zero.
4. **Stop MM2** — `kubectl scale kafkamirrormaker2 east-to-west --replicas=0 -n kafka-west`.
5. **Verify offsets landed**, then **repoint clients**.

Test it with a quarterly game day, driven by someone who didn't write the
runbook. An untested DR plan is a document, not a capability.

> This phase needs two clusters and is not runnable on the single-node local
> lab. Use it as a reference when you stand up a second cluster.
