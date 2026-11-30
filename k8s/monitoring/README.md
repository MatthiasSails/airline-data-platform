# monitoring: Prometheus and Grafana on the EKS cluster

Minimal `kube-prometheus-stack` in namespace `monitoring`: Prometheus scrapes three sources,
Grafana shows one dashboard of our own. No Alertmanager, no persistent storage, no public
hostname. Installed by step 8 of [`k8s/hello/up.sh`](../hello/up.sh); it dies with the cluster.

## Runbook

| Question | Command (from the repo root) |
|---|---|
| Open Grafana | `kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80`, then <http://localhost:3000/d/airline-architecture> (no login) |
| Port-forward says `lost connection to pod` | Grafana's pod was replaced (e.g. by `helm upgrade`); start the port-forward again |
| Install / upgrade the stack | `helm upgrade --install monitoring prometheus-community/kube-prometheus-stack --version 94.2.2 -n monitoring --create-namespace -f k8s/monitoring/values.yaml --wait` |
| Check a values change before applying it | same `helm template …` instead of `helm upgrade --install`, then grep the output |
| Load the dashboard after editing the JSON | `kubectl -n monitoring create configmap grafana-dashboard-architecture --from-file=architecture.json=k8s/monitoring/dashboards/architecture.json --dry-run=client -o yaml \| kubectl label --local -f - grafana_dashboard=1 -o yaml \| kubectl apply -f -` |
| Is everything scraped? | `kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090`, then <http://localhost:9090/targets>: three jobs, all `up` |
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

## Rules

- **Grafana has no login; anonymous users are admins.** The only way in is `kubectl
  port-forward`, which needs an IAM principal with an EKS access entry. A public hostname for
  Grafana needs a login first.
- **The dashboard lives in git.** Grafana has no persistent volume, so changes saved in the UI
  are lost when the pod restarts. Edit `dashboards/architecture.json` (or copy the JSON model out
  of the UI) and reload it with the runbook row above.
- **Size:** about 12,900 series; Prometheus about 80 Mi, Grafana about 440 Mi with its sidecars.
  With the chart defaults it was about 95,900 series, 71 % of them from the API server; that
  scrape, the chart's rules and its dashboards are switched off in `values.yaml`.
- **No application metrics.** gold-api has no `/metrics` endpoint. Scraping one needs a
  `ServiceMonitor`, a custom resource that the CI deploy role cannot create, so it would go into
  `up.sh`.
