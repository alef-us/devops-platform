# devops-platform

[![CI](https://github.com/alef-us/devops-platform/actions/workflows/ci.yml/badge.svg)](https://github.com/alef-us/devops-platform/actions/workflows/ci.yml)

An end-to-end DevOps portfolio project: a small ASP.NET Core API taken from source code to a monitored Kubernetes deployment, with every step automated and tested.

## Roadmap

Each step is delivered as an issue, a feature branch and a pull request that CI must pass before merge.

- [x] **Step 1. Application and CI.** ASP.NET Core minimal API (.NET 10), xUnit tests, GitHub Actions: format check, build, tests, coverage. ([#1](https://github.com/alef-us/devops-platform/issues/1))
- [x] **Step 2. Container image.** Multi-stage non-root Dockerfile, Hadolint, container smoke test, Trivy scan, publish to GHCR. ([#2](https://github.com/alef-us/devops-platform/issues/2))
- [x] **Step 3. Kubernetes.** Helm chart, `helm lint` and kubeconform, end-to-end deploy to a kind cluster in CI. ([#3](https://github.com/alef-us/devops-platform/issues/3))
- [x] **Step 4. Observability.** Prometheus metrics, kube-prometheus-stack, ServiceMonitor and a Grafana dashboard. ([#4](https://github.com/alef-us/devops-platform/issues/4))
- [ ] **Step 5. Infrastructure as Code.** Terraform for Azure (AKS, ACR, Log Analytics), validated in CI; plan, apply and destroy on demand via OIDC. ([#5](https://github.com/alef-us/devops-platform/issues/5))
- [ ] **Step 6. Continuous delivery.** Versioned releases and on-demand deployment to AKS. ([#6](https://github.com/alef-us/devops-platform/issues/6))

## The API

| Endpoint | Purpose |
|---|---|
| `GET /` | Service name, version, environment and host |
| `GET /healthz` | Liveness probe: the process answers |
| `GET /readyz` | Readiness probe: dependencies are usable |
| `GET /metrics` | Prometheus metrics, including HTTP request counts and durations |
| `GET/POST /api/todos`, `GET/PUT/DELETE /api/todos/{id}` | Todo CRUD with validation (RFC 7807 problem details on errors) |

## Run locally

Requires the [.NET 10 SDK](https://dotnet.microsoft.com/download).

```bash
dotnet run --project src/DevopsPlatform.Api        # http://localhost:5212
dotnet test                                        # unit and integration tests
dotnet format --verify-no-changes                  # the same style gate as CI
```

## Container image

Every commit on `main` that passes the pipeline is published to [GHCR](https://github.com/alef-us/devops-platform/pkgs/container/devops-platform) as `latest`, `sha-<short>` and `sha-<long>`, with BuildKit provenance and an SBOM attestation.

```bash
docker run --rm -p 8080:8080 --read-only --tmpfs /tmp --cap-drop ALL \
  --security-opt no-new-privileges ghcr.io/alef-us/devops-platform:latest
scripts/smoke-test.sh http://localhost:8080        # needs bash, curl and jq
```

| | |
|---|---|
| Base | `mcr.microsoft.com/dotnet/aspnet:10.0.15-noble-chiseled` (kept current by Dependabot): no shell, no package manager |
| User | numeric non-root uid `1654`, so Kubernetes `runAsNonRoot` can verify it |
| Version | `GET /` reports the commit SHA the image was built from |
| Logs | JSON, one object per line |

What CI checks before anything is published:

1. **Hadolint** on the Dockerfile, **shellcheck** on the scripts.
2. The image runs as a numeric non-root user.
3. The container runs hardened (read-only root filesystem, all capabilities dropped, `no-new-privileges`) and passes [`scripts/smoke-test.sh`](scripts/smoke-test.sh), including the exact build version.
4. Every log line is valid JSON.
5. **Trivy**: the full report goes to the [Security tab](https://github.com/alef-us/devops-platform/security/code-scanning), a CycloneDX SBOM is kept as an artifact, and the build fails on HIGH or CRITICAL vulnerabilities that have a fix.

## Kubernetes

The [Helm chart](charts/devops-platform-api/) deploys the API as a `ClusterIP`
Service and a hardened Deployment: non-root uid `1654`, read-only root
filesystem, dropped capabilities, no service-account token, resource
requests/limits, and startup, liveness and readiness probes.

CI lints the chart, validates both default and HPA-enabled manifests against
Kubernetes 1.37 schemas, then loads the already-scanned image into a kind
cluster, installs the chart and runs the smoke test through the Service.

For a cluster with access to GHCR:

```bash
helm upgrade --install devops-platform-api ./charts/devops-platform-api \
  --namespace devops --create-namespace --set image.tag=latest
kubectl rollout status deployment/devops-platform-api -n devops
kubectl port-forward -n devops service/devops-platform-api 8080:80
scripts/smoke-test.sh http://localhost:8080
```

The chart includes an optional CPU-based HPA, disabled by default. **Do not
enable it for real traffic yet:** the API stores todos in process memory, so
replicas would have different data. Externalize the store before scaling.
See the [chart README](charts/devops-platform-api/README.md) for details.

## Observability

`GET /metrics` exports prometheus-net HTTP counters and duration histograms.
To monitor the API, install `kube-prometheus-stack` (CI uses `96.9.1`) as
release `monitoring` in namespace `devops`, then upgrade the API release with
`--reuse-values --set monitoring.enabled=true`. This creates a ServiceMonitor
and a dashboard ConfigMap for Grafana's dashboard sidecar. For a different
stack release name, set `monitoring.release` accordingly.

In Prometheus, query `up{namespace="devops",service="devops-platform-api"}`:
the API target should return `1`. The **DevOps API: devops / devops-platform-api**
Grafana dashboard plots request rate by method from the same Service.
CI sends HTTP requests and checks the **scraped** counter, not just `/metrics`.

## Azure infrastructure

Terraform for the temporary Azure environment lives in [infra](infra/).
Pull requests run formatting, offline-backend initialization, validation,
TFLint and Checkov without Azure credentials. The state backend is separate
from the disposable resource group. Static checks do not provision resources.

The public lab draft uses AKS Free with Entra ID, disabled local accounts
and an API restricted to one trusted IPv4 `/32`. ACR Basic disables both
admin credentials and anonymous image pulls. The single node pool allows
50 pods and remains available to the API workload.

**Step 5 is not ready to apply:** the full Checkov scan still reports policy
failures, including requirements for private AKS, a paid SLA and Premium ACR
features. No checks are excluded. State storage bootstrap, OIDC trust and
manual plan/apply/destroy workflows are not implemented or tested yet.
The [more expensive private architecture draft](https://github.com/alef-us/devops-platform/pull/27)
is a separate, unapproved alternative, not a prerequisite to run this lab.

## License

[MIT](LICENSE)
