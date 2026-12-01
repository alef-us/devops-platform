# devops-platform-api Helm chart

Installs the API as a Kubernetes `Deployment` behind a `ClusterIP` `Service`.
The chart defaults to the public `ghcr.io/alef-us/devops-platform:latest` image.
For repeatable deployments, set an immutable `sha-<commit>` tag instead.

## Install

From the repository root, with Helm and `kubectl` configured for the target
cluster:

```bash
helm upgrade --install devops-platform-api ./charts/devops-platform-api \
  --namespace devops --create-namespace \
  --set image.tag=latest

kubectl rollout status deployment/devops-platform-api -n devops
kubectl port-forward -n devops service/devops-platform-api 8080:80
scripts/smoke-test.sh http://localhost:8080
```

The chart sets secure pod defaults: non-root uid `1654`, read-only root
filesystem, no privilege escalation, all Linux capabilities dropped, the
RuntimeDefault seccomp profile, and no mounted service-account token. It
includes startup, liveness and readiness probes, CPU/memory requests and
limits, and a writable, size-limited `/tmp` volume.

## Horizontal autoscaling

An optional `autoscaling/v2` HPA can be rendered with:

```bash
helm template devops-platform-api ./charts/devops-platform-api \
  --set autoscaling.enabled=true
```

It targets CPU utilization against the configured CPU request. The HPA is
disabled by default and requires a metrics API such as Metrics Server.

**Do not enable it for real traffic yet.** The demo API currently stores todos
in process memory, so each replica would have a different view and data would
be lost when a pod restarts. Externalize the store before scaling beyond one
replica.

## Validate

```bash
helm lint --strict ./charts/devops-platform-api
helm template devops-platform-api ./charts/devops-platform-api \
  --namespace devops | kubeconform -strict -summary -kubernetes-version 1.37.0 -
```

CI checks both the default manifests and the optional HPA, then installs the
chart in a kind cluster and runs the API smoke test through the Service.

See [`values.yaml`](values.yaml) for all configurable values.
