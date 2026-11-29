# monitoring — Prometheus + Grafana on the EKS hello-world cluster

Minimal `kube-prometheus-stack` in namespace `monitoring`: Prometheus scrapes three sources,
Grafana shows one dashboard of our own. No Alertmanager, no persistent storage, no public
hostname. Installed by step 8 of [`k8s/hello/up.sh`](../hello/up.sh); it dies with the cluster.

## Runbook

| Question | Command (from the repo root) |
|---|---|
| Open Grafana | `kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80`, then <http://localhost:3000/d/airline-architecture> (no login) |
| Port-forward says *lost connection to pod* | Grafana's pod was replaced (e.g. by `helm upgrade`); start the port-forward again |
| Install / upgrade the stack | `helm upgrade --install monitoring prometheus-community/kube-prometheus-stack --version 94.2.2 -n monitoring --create-namespace -f k8s/monitoring/values.yaml --wait` |
| Check a values change before applying it | same `helm template …` instead of `helm upgrade --install`, then grep the output |
| Load the dashboard after editing the JSON | `kubectl -n monitoring create configmap grafana-dashboard-architecture --from-file=architecture.json=k8s/monitoring/dashboards/architecture.json --dry-run=client -o yaml \| kubectl label --local -f - grafana_dashboard=1 -o yaml \| kubectl apply -f -` |
| Is everything scraped? | `kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090`, then <http://localhost:9090/targets> — three jobs, all *up* |
| How much does it cost the nodes? | `kubectl top pods -n monitoring --containers` |
| Remove it | `helm uninstall monitoring -n monitoring` (the CRDs stay; `kubectl delete ns monitoring` for the rest) |

## What runs

| Pod | Role |
|---|---|
| `prometheus-…-0` | time-series database; pulls `/metrics` from every target every 30 s, keeps 12 h in an emptyDir |
| `monitoring-kube-prometheus-operator` | turns `ServiceMonitor` objects into Prometheus scrape config |
| `monitoring-grafana` | UI; two sidecars load data sources and dashboards from labelled ConfigMaps |
| `monitoring-kube-state-metrics` | what Kubernetes wants and has: pods, nodes, restarts, requests |
| `monitoring-prometheus-node-exporter` (one per node) | the EC2 machine itself: CPU, memory, disk, network |

Container CPU and memory come from the kubelet (cAdvisor), which runs on every node anyway.

## Notes

- **Grafana has no login.** Anonymous users are admins. That is acceptable only because the
  sole way in is `kubectl port-forward`, which needs an IAM principal with an EKS access entry.
  Giving Grafana a public hostname (e.g. through the Cloudflare tunnel) means turning a login on
  first.
- **The dashboard lives in git, not in Grafana.** Grafana has no persistent volume, so anything
  saved in the UI is gone when its pod restarts. Edit `dashboards/architecture.json` (or build it
  in the UI and copy the JSON model back), then reload it with the runbook row above.
- **Measured sizes (2026-11-30):** ~12,900 series; Prometheus ~80 Mi, Grafana ~440 Mi including
  its sidecars, 6 pods in total. Before the API server and the chart's own rules and dashboards
  were switched off it was ~95,900 series and Prometheus ~380 Mi — the API server alone was 71 %
  of all series.
- **App-level metrics are not scraped.** gold-api has no `/metrics` endpoint yet. Adding one
  would need a `ServiceMonitor`, which is a CRD object — the CI deploy role
  (`AmazonEKSEditPolicy`) cannot create those, so it would belong in `up.sh` like
  `k8s/hello/gold-secret.yaml`.
