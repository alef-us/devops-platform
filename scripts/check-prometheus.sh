#!/usr/bin/env bash
# Check the observability deployment in the CI kind cluster.
set -euo pipefail

kubectl -n devops rollout status statefulset -l app.kubernetes.io/name=prometheus --timeout=120s
kubectl -n devops port-forward svc/prometheus-operated 19090:9090 >/tmp/prometheus-forward.log 2>&1 &
prom_pid=$!
kubectl -n devops port-forward svc/devops-platform-api 18080:80 >/tmp/api-forward.log 2>&1 &
api_pid=$!
kubectl -n devops port-forward svc/monitoring-grafana 13000:80 >/tmp/grafana-forward.log 2>&1 &
grafana_pid=$!
trap 'kill "$prom_pid" "$api_pid" "$grafana_pid" 2>/dev/null || true' EXIT
curl -fsS --retry 30 --retry-connrefused --retry-delay 1 http://localhost:19090/-/ready

value() {
    curl -fsSG --max-time 10 http://localhost:19090/api/v1/query --data-urlencode "query=$1" |
        jq -er 'if .status == "success" then .data.result[0].value[1] // "0" else error(.error) end'
}

labels='namespace="devops",service="devops-platform-api"'
count="sum(http_requests_received_total{$labels,method=\"POST\"})"
for _ in $(seq 1 45); do
    up=$(value "max(up{$labels})")
    [[ "$up" == 1 ]] && break
    sleep 2
done
[[ "$up" == 1 ]] || { echo "Prometheus has no UP API target" >&2; exit 1; }
before=$(value "$count")
bash scripts/smoke-test.sh http://localhost:18080 "$GITHUB_SHA"
for _ in $(seq 1 30); do
    after=$(value "$count")
    if (( after >= before + 2 )); then
        echo "Prometheus scraped the two smoke-test POST requests: $before -> $after"
        break
    fi
    sleep 2
done
(( after >= before + 2 )) || { echo "Expected two additional POST requests, got $before -> $after" >&2; exit 1; }

# Read the generated credentials only in the ephemeral CI cluster, never in the log.
password=$(kubectl -n devops get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d)
uid=$(kubectl -n devops get configmap devops-platform-api-dashboard -o json |
    jq -er '.data["devops-platform-api.json"] | fromjson | .uid')
grafana=http://localhost:13000
dashboard=$(curl -fsS --user "admin:$password" "$grafana/api/dashboards/uid/$uid")
query=$(jq -er '.dashboard.panels[0].targets[0].expr' <<< "$dashboard")
curl -fsSG --user "admin:$password" "$grafana/api/datasources/proxy/uid/prometheus/api/v1/query" \
    --data-urlencode "query=${query//\$__rate_interval/2m}" |
    jq -e '.status == "success" and any(.data.result[]; .metric.method == "POST" and (.value[1] | tonumber) > 0)'
