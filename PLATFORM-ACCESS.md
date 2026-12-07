# Platform access: Rancher, Prometheus and Grafana

This guide documents the DNS and Ingress setup for the platform services running in the
Builder EKS cluster (`psdit-k8s-banking-eks`) and published through NGINX Ingress and the
Route 53 hosted zone in the Root DNS account.

It follows the same pattern as `app-dns.json` and `app-ingress.yaml`.

## Files in this workspace

| File | Purpose |
|---|---|
| `rancher-dns.json` | Route 53 CNAME for `rancher.psditconsulting.online` |
| `rancher-ingress.yaml` | NGINX Ingress for the Rancher UI |
| `prometheus-dns.json` | Route 53 CNAME for `prometheus.psditconsulting.online` |
| `prometheus-ingress.yaml` | NGINX Ingress for the Prometheus UI |
| `grafana-dns.json` | Route 53 CNAME for `grafana.psditconsulting.online` |
| `grafana-ingress.yaml` | NGINX Ingress for Grafana |
| `letsencrypt-prod.yaml` | cert-manager `ClusterIssuer` used by the Prometheus and Grafana Ingresses |

> Note: the existing demo app uses `app-ingress.yaml`, so these new Ingress files use the
> `.yaml` extension as well.

## Fixed values used by these files

| Setting | Value |
|---|---|
| AWS CLI profile | `root-dns` |
| AWS account | `101257774115` |
| Hosted zone | `psditconsulting.online` (`Z05928312YPBSMAGGV2UW`) |
| Region | `eu-north-1` |
| EKS cluster | `psdit-k8s-banking-eks` (Builder account `298521811218`) |
| Ingress class | `nginx` |
| Ingress NLB | `k8s-ingressn-ingressn-5ea4c03a88-23bea7b1946e35d9.elb.eu-north-1.amazonaws.com` |
| Monitoring namespace | `monitoring` |
| Helm release name | `kube-prometheus-stack` |

All three DNS records are CNAMEs pointing at the same NGINX Ingress NLB. The NLB hostname
is already written into the three `*-dns.json` files.

If the NGINX LoadBalancer Service is ever recreated, its NLB hostname changes. Update the
`Value` in all three DNS files before running the Route 53 commands again.

## Architecture

```text
Browser
  |
  |  DNS CNAME (Route 53, Root DNS account)
  v
NGINX Ingress NLB (Builder account)
  |
  |  Ingress rules (ingressClassName: nginx)
  +--> rancher.psditconsulting.online    -> cattle-system/rancher:80
  +--> prometheus.psditconsulting.online -> monitoring/kube-prometheus-stack-kube-prometheus-prometheus:9090
  +--> grafana.psditconsulting.online    -> monitoring/kube-prometheus-stack-grafana:80
```

The `kube-prometheus-stack` service names above assume the Helm release is named
`kube-prometheus-stack` in the `monitoring` namespace. If you install the chart with a
different release name, update the `service.name` fields in the Prometheus and Grafana
Ingress files.

## Prerequisites

1. `kubectl` is configured for the cluster:

   ```bash
   aws eks update-kubeconfig \
     --region eu-north-1 \
     --name psdit-k8s-banking-eks \
     --profile default

   kubectl get nodes
   ```

2. NGINX Ingress is installed and has an NLB address:

   ```bash
   kubectl get service ingress-nginx-controller -n ingress-nginx
   ```

3. cert-manager is installed:

   ```bash
   kubectl get pods -n cert-manager
   ```

4. The `root-dns` profile points at the Root DNS account:

   ```bash
   aws sts get-caller-identity --profile root-dns
   ```

   The returned account must be `101257774115`.

## 1. Confirm the Ingress NLB hostname

```bash
kubectl get service ingress-nginx-controller -n ingress-nginx

NLB_DNS="$(kubectl get service ingress-nginx-controller -n ingress-nginx \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
printf '%s\n' "$NLB_DNS"
```

The result should match the value in the three `*-dns.json` files. If it does not, update
those files before continuing.

## 2. Install or upgrade Rancher

Rancher is already installed in this cluster, but this is the full installation command
for reference. Replace the email with an address you monitor.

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
  --set letsEncrypt.email=ejobjason4@gmail.com \
  --set letsEncrypt.ingress.class=nginx
```

If the release already exists and you only want to add the Ingress settings, preserve the
existing values:

```bash
helm upgrade rancher rancher-latest/rancher \
  --namespace cattle-system \
  --reuse-values \
  --set ingress.ingressClassName=nginx \
  --set ingress.tls.source=letsEncrypt \
  --set letsEncrypt.email=ejobjason4@gmail.com \
  --set letsEncrypt.ingress.class=nginx
```

Verify:

```bash
kubectl rollout status deployment/rancher -n cattle-system
kubectl get issuer rancher -n cattle-system
kubectl get ingress rancher -n cattle-system
```

The Rancher chart creates its own Ingress named `rancher`. `rancher-ingress.yaml` matches
that Ingress and adds `ingressClassName: nginx`. Apply it only if the chart-created Ingress
is missing the class. Do not create a second Ingress with a different name and the same
host, because duplicate host rules conflict in NGINX.

The Rancher chart uses its own `Issuer` in `cattle-system`, not the `letsencrypt-prod`
`ClusterIssuer`.

## 3. Install Prometheus and Grafana

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update prometheus-community

helm upgrade --install kube-prometheus-stack \
  prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --create-namespace \
  --set grafana.adminPassword='REPLACE_WITH_A_STRONG_PASSWORD'
```

Wait for the workloads and confirm the service names used by the Ingress files:

```bash
kubectl get pods -n monitoring
kubectl get service -n monitoring

kubectl get service kube-prometheus-stack-kube-prometheus-prometheus -n monitoring
kubectl get service kube-prometheus-stack-grafana -n monitoring
```

## 4. Create the Let's Encrypt ClusterIssuer

Prometheus and Grafana use the `letsencrypt-prod` `ClusterIssuer`. `letsencrypt-prod.yaml`
is already set to `ejobjason4@gmail.com`; confirm it before applying.

```bash
kubectl apply -f letsencrypt-prod.yaml
kubectl get clusterissuer letsencrypt-prod
```

Wait until `READY` is `True`.

## 5. Apply the Ingresses

Install the workloads first so the Services exist, then apply the Ingresses:

```bash
kubectl apply -f rancher-ingress.yaml
kubectl apply -f prometheus-ingress.yaml
kubectl apply -f grafana-ingress.yaml

kubectl get ingress -A
```

The Prometheus and Grafana Ingresses must be in the `monitoring` namespace, and the
Rancher Ingress must be in `cattle-system`.

## 6. Create the Route 53 records

Each JSON file uses the `UPSERT` action, so the commands are safe to rerun.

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

Each command prints a change ID such as `/change/C0123456789ABCDEFGHIJ`. Check that the
change reached `INSYNC`:

```bash
aws route53 get-change \
  --id /change/C0123456789ABCDEFGHIJ \
  --profile root-dns
```

List the records to confirm all three exist:

```bash
aws route53 list-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --profile root-dns \
  --query "ResourceRecordSets[?contains(Name, 'psditconsulting.online')]" \
  --output table
```

## 7. Verify DNS, routing and TLS

DNS resolution:

```bash
nslookup rancher.psditconsulting.online
nslookup prometheus.psditconsulting.online
nslookup grafana.psditconsulting.online
```

HTTP should redirect to HTTPS, and HTTPS should serve a valid Let's Encrypt certificate:

```bash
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

Both `prometheus-tls` and `grafana-tls` must reach `Ready=True`. If issuance fails, inspect
the `Certificate`, `Order`, `Challenge` and cert-manager logs, and confirm the hostname
resolves to the NLB and port 80 reaches NGINX.

## Accessing Grafana

The chart stores the Grafana admin password in a Secret. Retrieve it with:

```bash
kubectl get secret kube-prometheus-stack-grafana -n monitoring \
  -o jsonpath='{.data.admin-password}' | base64 -d
printf '\n'
```

The default username is `admin`. Change the password after the first login.

## Security note for Prometheus

The Prometheus UI has no built-in authentication. Exposing it publicly lets anyone who
knows the hostname read metrics and query the API. Before using this in production, add
authentication, restrict access, or do not expose Prometheus publicly.

Optional basic authentication with NGINX:

```bash
htpasswd -c auth admin
kubectl create secret generic prometheus-basic-auth \
  --namespace monitoring \
  --from-file=auth
```

Add these annotations to `prometheus-ingress.yaml` and reapply it:

```yaml
annotations:
  cert-manager.io/cluster-issuer: letsencrypt-prod
  nginx.ingress.kubernetes.io/auth-type: basic
  nginx.ingress.kubernetes.io/auth-secret: prometheus-basic-auth
  nginx.ingress.kubernetes.io/auth-realm: "Authentication Required"
```

## Troubleshooting

- **404 from NGINX**: confirm the Ingress has `ingressClassName: nginx`, the host matches
  exactly, and the backend Service name and port are correct.
- **503 from NGINX**: the backend Service has no ready endpoints. Check
  `kubectl get endpoints -n <namespace> <service>` and the workload pods.
- **DNS does not resolve**: confirm the Route 53 change is `INSYNC`, then check for local
  resolver or negative caching with `dig +short <hostname> @1.1.1.1`.
- **Certificate stays `False`**: confirm DNS resolves to the NLB, the NGINX Service is
  reachable on ports 80 and 443, the `ClusterIssuer` is `Ready=True`, and the
  `ingressClassName` in the issuer solver matches the Ingress.
- **Rancher Ingress has no address**: the chart-created Ingress has no class. Set
  `ingress.ingressClassName=nginx` with Helm or apply `rancher-ingress.yaml`.

## Cleanup

Delete the Ingress resources:

```bash
kubectl delete -f rancher-ingress.yaml
kubectl delete -f prometheus-ingress.yaml
kubectl delete -f grafana-ingress.yaml
```

Delete the DNS records with `DELETE` change batches, or open each JSON file and replace
`"Action": "UPSERT"` with `"Action": "DELETE"` before rerunning the Route 53 commands.
