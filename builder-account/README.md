# Builder ID account — VPC, EKS, ECR and ingress

Account: `298521811218`  
CLI profile: `default`  
Region: `eu-north-1`  
Cluster: `psdit-k8s-banking-eks`  
ECR repository: `psdit-k8s-banking-app`

This root module creates the networking and Kubernetes infrastructure for the banking
platform. The public DNS zone stays in the Main account (`101257774115`); this account owns
the EKS cluster, the NLB and the workloads.

---

## What this module creates

| Area | Resources |
|---|---|
| Network | VPC `10.40.0.0/16`, 2 public subnets, 2 private subnets, internet gateway, one NAT Gateway, route tables |
| EKS | Control plane (Kubernetes `1.36`), managed node group in private subnets, CloudWatch control-plane logs |
| IAM | Cluster role, node role, OIDC provider, AWS Load Balancer Controller IRSA role/policy |
| Registry | Private ECR repository with scan-on-push and a 30-image lifecycle policy |
| Add-on | AWS Load Balancer Controller Helm release in `kube-system` |

Subnets are tagged for load-balancer discovery:

- public: `kubernetes.io/role/elb=1`
- private: `kubernetes.io/role/internal-elb=1`
- both: `kubernetes.io/cluster/psdit-k8s-banking-eks=shared`

---

## Prerequisites

1. `default` resolves to the Builder account:

   ```bash
   aws sts get-caller-identity --profile default
   # Account must be 298521811218
   ```

2. Terraform `>= 1.10.0`.

3. The Builder state bucket exists:

   ```bash
   aws s3api head-bucket \
     --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 \
     --profile default
   ```

4. `kubectl` and Helm are installed and can reach the cluster after it is created.

5. Your public IP for the EKS API allow-list:

   ```bash
   curl -4 https://checkip.amazonaws.com
   ```

> The local `terraform.tfvars` currently uses `0.0.0.0/0`. Replace it with
> `YOUR.PUBLIC.IP/32` before applying.

---

## Configure variables

```bash
cd builder-account
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
aws_region   = "eu-north-1"
project_name = "psdit-k8s-banking"
environment  = "dev"
vpc_cidr     = "10.40.0.0/16"
cluster_name = "psdit-k8s-banking-eks"

cluster_endpoint_public_access       = true
cluster_endpoint_public_access_cidrs = ["YOUR.PUBLIC.IP/32"]

node_instance_types = ["m7i-flex.large"]
node_desired_size   = 2
node_min_size       = 1
node_max_size       = 3

enable_nat_gateway  = true
ecr_repository_name = "psdit-k8s-banking-app"
```

---

## Initialize and validate

```bash
terraform init
terraform fmt -recursive
terraform validate
```

---

## Apply in two stages (fresh account)

`provider.tf` configures the Kubernetes and Helm providers from the EKS endpoint. Those
providers cannot initialize until the cluster exists, so on a brand-new account apply the
AWS infrastructure first.

**Stage 1 — AWS infrastructure and EKS:**

```bash
terraform apply \
  -target=aws_eks_cluster.this \
  -target=aws_eks_node_group.this \
  -target=aws_ecr_repository.app \
  -target=aws_iam_openid_connect_provider.eks
```

**Stage 2 — Kubernetes/Helm providers and the Load Balancer Controller:**

```bash
terraform apply
```

> If Stage 1 still tries to configure the Helm/Kubernetes providers, temporarily comment out
> `provider "kubernetes"`, `provider "helm"`, and
> `resource "helm_release" "aws_load_balancer_controller"`, apply, then restore them and run
> the full apply. If the cluster already exists, skip the stages and run a normal
> `terraform plan` / `terraform apply`.

---

## Connect kubectl

```bash
aws eks update-kubeconfig \
  --region eu-north-1 \
  --name psdit-k8s-banking-eks \
  --profile default

kubectl get nodes -o wide
kubectl get pods -A
```

---

## AWS Load Balancer Controller

Terraform installs the controller and its IAM. Verify:

```bash
kubectl rollout status deployment/aws-load-balancer-controller -n kube-system
kubectl get pods -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller
```

The controller is what turns a `type: LoadBalancer` Service with the right annotations into
a **Network Load Balancer**. Without the controller, that Service becomes a Classic ELB and
the `aws-load-balancer-type: nlb` annotation has no effect.

If the controller was previously installed by hand, import it once so Terraform adopts it:

```bash
terraform import helm_release.aws_load_balancer_controller \
  kube-system/aws-load-balancer-controller
```

When upgrading the chart, also refresh `aws-load-balancer-controller-policy.json` from the
matching upstream release.

---

## Install NGINX Ingress and create the NLB

```bash
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo update ingress-nginx

helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx \
  --namespace ingress-nginx \
  --create-namespace \
  --set controller.service.type=LoadBalancer \
  --set-string 'controller.service.annotations.service\.beta\.kubernetes\.io/aws-load-balancer-type=external' \
  --set-string 'controller.service.annotations.service\.beta\.kubernetes\.io/aws-load-balancer-nlb-target-type=ip' \
  --set-string 'controller.service.annotations.service\.beta\.kubernetes\.io/aws-load-balancer-scheme=internet-facing'
```

Wait for the controller and capture the NLB hostname:

```bash
kubectl rollout status deployment/ingress-nginx-controller -n ingress-nginx
kubectl get service ingress-nginx-controller -n ingress-nginx

LB_DNS="$(kubectl get service ingress-nginx-controller -n ingress-nginx \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
printf '%s\n' "$LB_DNS"
```

`EXTERNAL-IP` stays `<pending>` until the NLB is provisioned. The hostname changes if the
Service is recreated; update every DNS record afterwards.

### Traefik alternative

The community NGINX Ingress Controller reached end of life in March 2026, and current Rancher
guidance points to Traefik. Use **one** controller per cluster. To use Traefik instead:

```bash
helm repo add traefik https://traefik.github.io/charts
helm repo update traefik

helm upgrade --install traefik traefik/traefik \
  --namespace traefik \
  --create-namespace \
  --set service.type=LoadBalancer \
  --set service.annotations.'service\.beta\.kubernetes\.io/aws-load-balancer-type'=external \
  --set service.annotations.'service\.beta\.kubernetes\.io/aws-load-balancer-nlb-target-type'=ip \
  --set service.annotations.'service\.beta\.kubernetes\.io/aws-load-balancer-scheme'=internet-facing \
  --set ingressClass.enabled=true \
  --set ingressClass.isDefaultClass=true
```

Then change `ingressClassName: nginx` to `ingressClassName: traefik` in every Ingress
(`app-ingress.yaml`, `rancher-ingress.yaml`, `prometheus-ingress.yaml`,
`grafana-ingress.yaml`) and the cert-manager solver class in `letsencrypt-prod.yaml`. Use the
Traefik NLB hostname from `kubectl get svc traefik -n traefik` in place of `$LB_DNS`.

---

## DNS: point the Root hosted zone at the NLB

The zone stays in the Main account. From the machine that has the `root-dns` profile, create
the CNAME (see [`../main-account/README.md`](../main-account/README.md)):

```bash
cat > app-dns.json <<EOF
{
  "Comment": "Point app.psditconsulting.online to the EKS ingress NLB",
  "Changes": [
    {
      "Action": "UPSERT",
      "ResourceRecordSet": {
        "Name": "app.psditconsulting.online",
        "Type": "CNAME",
        "TTL": 300,
        "ResourceRecords": [{"Value": "$LB_DNS"}]
      }
    }
  ]
}
EOF

aws route53 change-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --change-batch file://app-dns.json \
  --profile root-dns
```

Repeat for `rancher.psditconsulting.online`, `prometheus.psditconsulting.online`, and
`grafana.psditconsulting.online` using their `*-dns.json` files.

---

## Deploy the demo NGINX web server

```bash
kubectl create namespace demo-app
kubectl create deployment nginx-demo --image=nginx --namespace=demo-app
kubectl expose deployment nginx-demo --port=80 --target-port=80 --namespace=demo-app
```

First verify with an HTTP-only Ingress saved as `demo-ingress-http.yaml`:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: nginx-demo-ingress
  namespace: demo-app
spec:
  ingressClassName: nginx
  rules:
    - host: app.psditconsulting.online
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: nginx-demo
                port:
                  number: 80
```

```bash
kubectl apply -f demo-ingress-http.yaml
kubectl get ingress -n demo-app

nslookup app.psditconsulting.online
curl -I http://app.psditconsulting.online
```

The repository `app-ingress.yaml` requests TLS from cert-manager. Apply it after the next
section, or use the HTTP-only version for the first test.

---

## HTTPS with cert-manager

```bash
helm repo add jetstack https://charts.jetstack.io
helm repo update jetstack

helm upgrade --install cert-manager jetstack/cert-manager \
  --namespace cert-manager \
  --create-namespace \
  --set crds.enabled=true

kubectl rollout status deployment/cert-manager -n cert-manager
```

Edit `letsencrypt-prod.yaml` (replace the email), then:

```bash
kubectl apply -f letsencrypt-prod.yaml
kubectl get clusterissuer letsencrypt-prod      # wait for READY=True

kubectl apply -f app-ingress.yaml
kubectl get certificate -n demo-app
kubectl describe certificate app-tls -n demo-app
curl -I https://app.psditconsulting.online
```

HTTP-01 validation needs public DNS and port 80 reachable through the NLB.

---

## ECR login

```bash
aws ecr get-login-password --region eu-north-1 --profile default \
  | docker login --username AWS --password-stdin \
    298521811218.dkr.ecr.eu-north-1.amazonaws.com
```

Repository name: `psdit-k8s-banking-app` (override with `ecr_repository_name`).

---

## Platform services (next)

- Rancher: see the master [Phase 7](../README.md#12-phase-7--rancher).
- Prometheus and Grafana: see [`../PLATFORM-ACCESS.md`](../PLATFORM-ACCESS.md).
- ExternalDNS cross-account automation: see [`../externaldns/README.md`](../externaldns/README.md).

---

## Costs

EKS, EC2 workers, NAT Gateway, NLBs, EBS volumes, CloudWatch and data transfer are billable.
For a lab, keep one NAT Gateway, two workers, and one ingress NLB.

---

## Destroy

```bash
terraform plan -destroy
terraform destroy
```

Destroying the cluster does not delete the state bucket or the hosted zone. Back up
persistent data first.
