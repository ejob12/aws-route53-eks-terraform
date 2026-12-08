# Platform access: Rancher, Prometheus and Grafana

This guide covers the Kubernetes/Ingress side of the platform services running in the Builder
EKS cluster (`psdit-k8s-banking-eks`) and published through the ingress NLB and the Route 53
hosted zone in the Main (Root DNS) account.

It complements the master [README](README.md) Phases 5–9.

---

## Files in this workspace

| File | Purpose |
|---|---|
| `rancher-dns.json` | Route 53 CNAME for `rancher.psditconsulting.online` |
| `rancher-ingress.yaml` | NGINX Ingress for the Rancher UI |
| `prometheus-dns.json` | Route 53 CNAME for `prometheus.psditconsulting.online` |
| `prometheus-ingress.yaml` | NGINX Ingress for the Prometheus UI |
| `grafana-dns.json` | Route 53 CNAME for `grafana.psditconsulting.online` |
| `grafana-ingress.yaml` | NGINX Ingress for Grafana |
| `letsencrypt-prod.yaml` | cert-manager `ClusterIssuer` used by the Prometheus/Grafana Ingresses |

The `*-dns.json` files contain an **example** NLB hostname. Always replace it with the
current value from the cluster before applying.

---

## Fixed values

| Setting | Value |
|---|---|
| AWS CLI profile | `root-dns` |
| AWS account | `101257774115` |
| Hosted zone | `psditconsulting.online` (`Z05928312YPBSMAGGV2UW`) |
| Region | `eu-north-1` |
| EKS cluster | `psdit-k8s-banking-eks` (Builder account `298521811218`) |
| Ingress class | `nginx` (or `traefik` if you chose the alternative) |
| Monitoring namespace | `monitoring` |
| Helm release name | `kube-prometheus-stack` |

All three DNS records are CNAMEs pointing at the same ingress NLB.

---

## Architecture

```text
Browser
  |
  |  DNS CNAME (Route 53, Main DNS account)
  v
Ingress NLB (Builder account)
  |
  |  Ingress rules
  +--> rancher.psditconsulting.online    -> cattle-system/rancher:80
  +--> prometheus.psditconsulting.online -> monitoring/kube-prometheus-stack-kube-prometheus-prometheus:9090
  +--> grafana.psditconsulting.online    -> monitoring/kube-prometheus-stack-grafana:80
```

If you install the chart with a different release name, update the `service.name` fields in
the Prometheus and Grafana Ingress files.

---

## Prerequisites

1. `kubectl` is configured for the cluster:

   ```bash
   aws eks update-kubeconfig \
     --region eu-north-1 \
     --name psdit-k8s-banking-eks \
     --profile default

   kubectl get nodes
   ```

2. Ingress is installed and has an NLB address:

   ```bash
   kubectl get service ingress-nginx-controller -n ingress-nginx
   # or: kubectl get svc traefik -n traefik
   ```

3. cert-manager is installed:

   ```bash
   kubectl get pods -n cert-manager
   ```

4. `root-dns` points at the Main DNS account:

   ```bash
   aws sts get-caller-identity --profile root-dns
   # Account must be 101257774115
   ```

---

## 1. Confirm the ingress NLB hostname

```bash
# NGINX
NLB_DNS="$(kubectl get service ingress-nginx-controller -n ingress-nginx \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"

# Traefik alternative
# NLB_DNS="$(kubectl get service traefik -n traefik \
#   -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"

printf '%s\n' "$NLB_DNS"
```

Update the `Value` in `rancher-dns.json`, `prometheus-dns.json` and `grafana-dns.json` to
match `$NLB_DNS` before applying them. The hostname changes if the Service is recreated.

---

## 2. Install or upgrade Rancher

```bash
helm repo add rancher-latest https://releases.rancher.com/server-charts/latest
helm repo update rancher-latest

helm upgrade --install rancher rancher-latest/rancher \
  --namespace cattle-system \
  --create-namespace \
  --set hostname=rancher.psditconsulting.online \
  --set replicas=1 \
  --set ingress.ingressClassName=nginx \
  --set ingress.tls.source=letsEncrypt \
  --set letsEncrypt.email=YOUR_EMAIL_ADDRESS \
  --set letsEncrypt.ingress.class=nginx
```

Replace `YOUR_EMAIL_ADDRESS`. For Traefik, use `ingress.ingressClassName=traefik` and
`letsEncrypt.ingress.class=traefik`.

If the release already exists and you only want to add the Ingress settings:

```bash
helm upgrade rancher rancher-latest/rancher \
  --namespace cattle-system \
  --reuse-values \
  --set ingress.ingressClassName=nginx \
  --set ingress.tls.source=letsEncrypt \
  --set letsEncrypt.email=YOUR_EMAIL_ADDRESS \
  --set letsEncrypt.ingress.class=nginx
```

Verify:

```bash
kubectl rollout status deployment/rancher -n cattle-system
kubectl get issuer rancher -n cattle-system
kubectl get ingress rancher -n cattle-system
```

The Rancher chart creates its own Ingress named `rancher` and its own `Issuer` in
`cattle-system` (not `letsencrypt-prod`). `rancher-ingress.yaml` matches that Ingress and
adds `ingressClassName`. Apply it only if the chart-created Ingress is missing the class. Do
not create a second Ingress with a different name and the same host.

Bootstrap password:

```bash
kubectl get secret bootstrap-secret -n cattle-system \
  -o go-template='{{.data.bootstrapPassword|base64decode}}{{"\n"}}'
```

---

## 3. Install Prometheus and Grafana

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update prometheus-community

helm upgrade --install kube-prometheus-stack \
  prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --create-namespace \
  --set grafana.adminPassword='REPLACE_WITH_A_STRONG_PASSWORD'

kubectl get pods -n monitoring
kubectl get service -n monitoring

kubectl get service kube-prometheus-stack-kube-prometheus-prometheus -n monitoring
kubectl get service kube-prometheus-stack-grafana -n monitoring
```

---

## 4. Let's Encrypt ClusterIssuer

`letsencrypt-prod.yaml` is used by the Prometheus and Grafana Ingresses. Replace its `email`
with an address you monitor, then apply:

```bash
kubectl apply -f letsencrypt-prod.yaml
kubectl get clusterissuer letsencrypt-prod      # wait for READY=True
```

For Traefik, update the solver `ingressClassName` in `letsencrypt-prod.yaml` to `traefik`.

---

## 5. Apply the Ingresses

Install the workloads first so the Services exist, then apply the Ingresses:

```bash
kubectl apply -f rancher-ingress.yaml
kubectl apply -f prometheus-ingress.yaml
kubectl apply -f grafana-ingress.yaml

kubectl get ingress -A
```

The Prometheus/Grafana Ingresses are in `monitoring`; Rancher is in `cattle-system`.

---

## 6. Create the Route 53 records

Each JSON uses `UPSERT`, so the commands are safe to rerun.

```bash
aws route53 change-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --change-batch file://rancher-dns.json \
  --profile root-dns

aws route53 change-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --change-batch file://prometheus-dns.json \
  --profile root-dns

aws route53 change-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --change-batch file://grafana-dns.json \
  --profile root-dns
```

Check a change:

```bash
aws route53 get-change --id /change/CHANGE_ID --profile root-dns
```

List records:

```bash
aws route53 list-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --profile root-dns \
  --query "ResourceRecordSets[?contains(Name, 'psditconsulting.online')]" \
  --output table
```

> If ExternalDNS is enabled (master Phase 9), do not also create these records manually.
> ExternalDNS creates them from the Ingresses. Use one owner per hostname.

---

## 7. Verify DNS, routing and TLS

```bash
nslookup rancher.psditconsulting.online
nslookup prometheus.psditconsulting.online
nslookup grafana.psditconsulting.online

curl -I http://rancher.psditconsulting.online
curl -I https://rancher.psditconsulting.online

curl -I http://prometheus.psditconsulting.online
curl -I https://prometheus.psditconsulting.online

curl -I http://grafana.psditconsulting.online
curl -I https://grafana.psditconsulting.online
```

Certificate status:

```bash
kubectl get certificate -n cattle-system
kubectl get certificate -n monitoring

kubectl describe certificate tls-rancher-ingress -n cattle-system
kubectl describe certificate prometheus-tls -n monitoring
kubectl describe certificate grafana-tls -n monitoring
```

`prometheus-tls` and `grafana-tls` must reach `Ready=True`.

---

## Accessing Grafana

```bash
kubectl get secret kube-prometheus-stack-grafana -n monitoring \
  -o jsonpath='{.data.admin-password}' | base64 -d
printf '\n'
```

Username: `admin`. Change the password after first login.

---

## Security note for Prometheus

The Prometheus UI has no built-in authentication. Exposing it publicly lets anyone who knows
the hostname read metrics and query the API. Before production, add authentication, restrict
access, or do not expose it publicly.

Optional NGINX basic auth:

```bash
htpasswd -c auth admin
kubectl create secret generic prometheus-basic-auth \
  --namespace monitoring \
  --from-file=auth
```

Add to `prometheus-ingress.yaml`:

```yaml
annotations:
  cert-manager.io/cluster-issuer: letsencrypt-prod
  nginx.ingress.kubernetes.io/auth-type: basic
  nginx.ingress.kubernetes.io/auth-secret: prometheus-basic-auth
  nginx.ingress.kubernetes.io/auth-realm: "Authentication Required"
```

---

## Troubleshooting

- **404 from ingress**: confirm the Ingress class, the exact host, and the backend
  Service/port.
- **503 from ingress**: the Service has no ready endpoints; check
  `kubectl get endpoints -n <namespace> <service>`.
- **DNS does not resolve**: confirm the Route 53 change is `INSYNC`; test with
  `dig +short <hostname> @1.1.1.1`.
- **Certificate stays `False`**: DNS must resolve to the NLB, ports 80/443 must reach the
  ingress controller, the issuer must be `READY=True`, and the solver class must match the
  Ingress class.
- **Rancher Ingress has no address**: set `ingress.ingressClassName` with Helm or apply
  `rancher-ingress.yaml`.

---

## Cleanup

```bash
kubectl delete -f rancher-ingress.yaml
kubectl delete -f prometheus-ingress.yaml
kubectl delete -f grafana-ingress.yaml
```

Delete the DNS records with `DELETE` change batches, or set
`"Action": "DELETE"` in each JSON and rerun. Uninstall the Helm releases if the services are
no longer needed. Keep the hosted zone and its NS/SOA records.
