
# Environment-Aware Multi-Cluster GitOps Deployment

This repository deploys an environment-aware NGINX application and a Prometheus/Grafana monitoring stack to separate development and production Kubernetes clusters.

## Architecture

```text
GitHub repository
        |
        v
Management Kubernetes cluster
└── Argo CD
    ├── Development cluster
    │   ├── NGINX
    │   ├── NGINX Prometheus exporter
    │   ├── kube-prometheus-stack
    │   ├── NGINX Grafana dashboard
    │   └── NGINX alert rules
    └── Production cluster
        ├── NGINX
        ├── NGINX Prometheus exporter
        ├── kube-prometheus-stack
        ├── NGINX Grafana dashboard
        └── NGINX alert rules
```

Argo CD runs only in the management cluster. It discovers registered workload clusters whose Argo CD cluster Secrets contain either:

```text
environment=dev
```

or:

```text
environment=prod
```

The ApplicationSets automatically generate one NGINX Application and one monitoring Application for each matching cluster.

## Repository structure

```text
.
├── .github/workflows/validate.yaml
├── applicationsets/
│   ├── monitoring-appset.yaml
│   ├── nginx-appset.yaml
│   └── project.yaml
├── bootstrap/bootstrap-app.yaml
├── charts/nginx/
│   ├── Chart.yaml
│   ├── templates/
│   │   ├── _helpers.tpl
│   │   ├── configmap.yaml
│   │   ├── deployment.yaml
│   │   ├── service.yaml
│   │   ├── servicemonitor.yaml
│   │   ├── prometheusrule.yaml
│   │   └── grafana-dashboard.yaml
│   ├── values-dev.yaml
│   ├── values-prod.yaml
│   └── values.yaml
└── monitoring/
    ├── values-dev.yaml
    └── values-prod.yaml
```

## Prerequisites

- One management Kubernetes cluster with Argo CD installed.
- One development Kubernetes cluster.
- One production Kubernetes cluster.
- `kubectl`, `helm`, and the `argocd` CLI.
- Network connectivity from the management cluster to both workload-cluster API servers.

## 1. Register the workload clusters

List the kubeconfig contexts:

```bash
kubectl config get-contexts
```

Register development:

```bash
argocd cluster add <DEV_CONTEXT> \
  --name development \
  --label environment=dev
```

Register production:

```bash
argocd cluster add <PROD_CONTEXT> \
  --name production \
  --label environment=prod
```

Verify:

```bash
argocd cluster list
```

If the installed Argo CD CLI does not support `--label`, register each cluster first and then label its generated cluster Secret:

```bash
kubectl -n argocd get secret \
  -l argocd.argoproj.io/secret-type=cluster
```

```bash
kubectl -n argocd label secret <DEVELOPMENT_CLUSTER_SECRET> environment=dev
kubectl -n argocd label secret <PRODUCTION_CLUSTER_SECRET> environment=prod
```

## 2. Push the repository

```bash
git add .
git commit -m "Complete multi-cluster GitOps deployment"
git push origin main
```

## 3. Bootstrap Argo CD

Run this against the management cluster:

```bash
kubectl apply -f bootstrap/bootstrap-app.yaml
```

Verify the generated Applications:

```bash
kubectl get applications -n argocd
```

Expected Applications:

```text
development-nginx
development-monitoring
production-nginx
production-monitoring
```

The exact prefix is taken from the Argo CD cluster name.

## 4. Verify NGINX

Development:

```bash
kubectl --context <DEV_CONTEXT> get all -n nginx
```

Production:

```bash
kubectl --context <PROD_CONTEXT> get all -n nginx
```

Port-forward the development Service:

```bash
kubectl --context <DEV_CONTEXT> \
  -n nginx port-forward service/nginx 8080:80
```

Open:

```text
http://localhost:8080
```

The development page should show the development message. The production page should show the production message and should run three replicas.

## 5. Verify monitoring

Development:

```bash
kubectl --context <DEV_CONTEXT> get pods -n monitoring
```

Production:

```bash
kubectl --context <PROD_CONTEXT> get pods -n monitoring
```

Get the Grafana admin password:

```bash
kubectl --context <DEV_CONTEXT> \
  -n monitoring \
  get secret monitoring-grafana \
  -o jsonpath='{.data.admin-password}' | base64 --decode
```

Port-forward Grafana:

```bash
kubectl --context <DEV_CONTEXT> \
  -n monitoring \
  port-forward service/monitoring-grafana 3000:80
```

Open:

```text
http://localhost:3000
```

The default Grafana username is:

```text
admin
```

A custom dashboard named **NGINX Multi-Cluster GitOps** is provisioned automatically.

Other useful dashboards include:

- Kubernetes cluster health
- Node CPU and memory
- Namespace workloads
- Deployment replicas
- Pod restarts
- Prometheus targets

The repository also provisions alerts for an unavailable NGINX exporter and a Deployment with no available replicas.

To verify NGINX metrics, check Prometheus targets for the NGINX ServiceMonitor or query:

```promql
nginx_up
```

```promql
nginx_http_requests_total
```

## Environment differences

| Configuration | Development | Production |
|---|---:|---:|
| NGINX replicas | 1 | 3 |
| Prometheus retention | 2 days | 7 days |
| Metrics scrape interval | 30 seconds | 15 seconds |
| CPU and memory | Small | Larger |
| HTML message | Development | Production |

## GitOps behavior

Argo CD is configured with:

- Automated synchronization
- Self-healing
- Pruning
- Retry with exponential backoff
- Namespace creation

A manual change made directly in a workload cluster will be detected as drift and reverted by Argo CD.

## GitHub Actions

The validation workflow:

- Lints the Helm chart with development values.
- Lints the Helm chart with production values.
- Renders both environments.
- Confirms the Deployment and ServiceMonitor are generated.

GitHub Actions validates only. Argo CD performs deployment, preserving the GitOps model.

## Important first-sync note

The NGINX chart creates a `ServiceMonitor`, whose CRD is installed by `kube-prometheus-stack`.

On the very first deployment, the NGINX Application may briefly report a missing `ServiceMonitor` CRD while monitoring is still installing. Argo CD retry and self-healing will synchronize it after the monitoring CRDs become available.

To avoid this temporary first-sync warning, initially set:

```yaml
metrics:
  serviceMonitor:
    enabled: false
```

in both environment values files, synchronize monitoring first, and then enable it again.
