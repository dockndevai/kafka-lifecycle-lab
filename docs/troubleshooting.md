# Troubleshooting

### Kafka never becomes `Ready`

Most common cause: the `version` in `local/kafka-local.yaml` isn't supported by
the installed operator. List supported versions and re-run:

```bash
make versions
KAFKA_VERSION=3.8.0 make deploy    # example
```

Then check the resource status:

```bash
kubectl -n kafka get kafka lab -o yaml | yq '.status'
kubectl -n kafka describe kafka lab
kubectl -n kafka logs deploy/strimzi-cluster-operator | tail -50
```

### Pods `Pending`

The single broker requests CPU/memory the kind nodes don't have, or the PVC
can't bind. Check:

```bash
kubectl -n kafka describe pod -l strimzi.io/cluster=lab
kubectl get pvc -n kafka
kubectl get storageclass
```

kind ships a default `standard` storageclass; if yours differs, set
`.storage.volumes[].class` in `local/kafka-local.yaml`.

### A rolling update is stuck

Almost always because rolling the next node would take a partition below
`min.insync.replicas`. On the single-node lab everything is RF=1, so this
shouldn't happen; in production, fix it in the topic config, not the operator.

### Can't produce/consume from my laptop

The local listener is internal — brokers advertise cluster-internal DNS names
your host can't resolve. Use `make smoke` (which `exec`s into a broker pod), or
add an external nodeport listener for host access.

### Clean slate

```bash
make clean     # delete the Kafka cluster, keep kind + operator
make destroy   # delete the whole kind cluster
```
