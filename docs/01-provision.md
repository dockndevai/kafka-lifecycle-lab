# 1. Provision — node pools as the unit of capacity

Under KRaft, a Kafka cluster is a set of nodes holding one or both roles:
**controller** (metadata quorum) and **broker** (data). `KafkaNodePool` lets you
group nodes by role, storage class, instance shape, and rack — and manage each
group independently.

The production reference (`manifests/01-node-pools.yaml` + `02-kafka.yaml`) uses
two pools: a small 3-node controller quorum and a 6-node broker pool.

Four things worth dwelling on:

- **JBOD is the wrapper, not the strategy.** Even for a single volume,
  `type: jbod` is the modern shape — you can add volumes later without
  recreating the pool. `kraftMetadata: shared` tells Strimzi which volume holds
  the KRaft metadata log.
- **`deleteClaim: false` is not optional in production.** It decides whether
  deleting the cluster CR takes your PVCs with it.
- **Rack awareness no longer implies affinity rules** (since 0.49.0). Setting
  `.spec.kafka.rack` makes Strimzi pass `broker.rack` to Kafka for replica
  placement, but it no longer adds pod anti-affinity for you. Add your own
  `topologySpreadConstraints` or the scheduler may stack brokers in one zone
  while Kafka believes they are spread — a silent single point of failure.
- **Separate the controller pool.** Controllers should be small, on their own
  storage class, and independently rollable.

The local lab (`local/kafka-local.yaml`) collapses this to a single
combined-role node so it fits on a laptop. Combined-role nodes are fine for dev;
split them for real workloads.
