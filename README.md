# AWS Route 53 + EKS — Cross-Account Banking Platform

A hands-on, end-to-end operating manual for running an **Amazon EKS** cluster in an
**AWS Builder ID account** while keeping the public **Route 53 hosted zone** in a separate
**Main (Root DNS) account**.

The repository already contains the Terraform and Kubernetes/Helm assets. This README is
the master runbook: it covers account preparation, AWS CLI profiles, cross-account IAM, S3
Terraform state, the two Terraform roots, the AWS Load Balancer Controller, NGINX (and the
Traefik alternative), manual and automated DNS, HTTPS, Rancher, Prometheus/Grafana, and the
banking application. Component-specific detail lives in the sub-READMEs linked from each
phase.

---

## Table of contents

1. [What this project builds](#1-what-this-project-builds)
2. [Fixed values and account map](#2-fixed-values-and-account-map)
3. [Repository layout](#3-repository-layout)
4. [Workstation prerequisites](#4-workstation-prerequisites)
5. [Phase 0 — AWS CLI profiles and cross-account IAM](#5-phase-0--aws-cli-profiles-and-cross-account-iam)
6. [Phase 1 — Terraform state buckets](#6-phase-1--terraform-state-buckets)
7. [Phase 2 — Main account Route 53 Terraform](#7-phase-2--main-account-route-53-terraform)
8. [Phase 3 — Builder account VPC, EKS, ECR and Load Balancer Controller](#8-phase-3--builder-account-vpc-eks-ecr-and-load-balancer-controller)
9. [Phase 4 — Ingress: NGINX (primary) and Traefik (alternative)](#9-phase-4--ingress-nginx-primary-and-traefik-alternative)
10. [Phase 5 — Manual DNS records and the demo application](#10-phase-5--manual-dns-records-and-the-demo-application)
11. [Phase 6 — HTTPS with cert-manager and Let's Encrypt](#11-phase-6--https-with-cert-manager-and-lets-encrypt)
12. [Phase 7 — Rancher](#12-phase-7--rancher)
13. [Phase 8 — Prometheus and Grafana](#13-phase-8--prometheus-and-grafana)
14. [Phase 9 — ExternalDNS cross-account automation](#14-phase-9--externaldns-cross-account-automation)
15. [Phase 10 — Banking application images and deployment](#15-phase-10--banking-application-images-and-deployment)
16. [Costs](#16-costs)
17. [Teardown](#17-teardown)
18. [Troubleshooting](#18-troubleshooting)
19. [Reference links](#19-reference-links)

---

## 1. What this project builds

Two independent AWS accounts cooperate:

```text
┌──────────────────────────────────────────────┐
│ MAIN / ROOT DNS ACCOUNT  (101257774115)       │
│                                               │
│  Route 53 public hosted zone                  │
│    psditconsulting.online                     │
│    Z05928312YPBSMAGGV2UW                      │
│                                               │
│  IAM role: TerraformRootDnsRole               │
│    - Route 53 record management               │
│    - Terraform state bucket access            │
│                                               │
│  (Phase 9) IAM role: ExternalDNSRoute53Role   │
│    - trusted by the Builder ExternalDNS role  │
└───────────────────▲──────────────────────────┘
                    │ cross-account IAM (AssumeRole)
┌───────────────────┴──────────────────────────┐
│ BUILDER ID ACCOUNT  (298521811218)           │
│                                               │
│  VPC, public/private subnets, NAT Gateway    │
│  EKS cluster: psdit-k8s-banking-eks          │
│  Managed node group (private subnets)        │
│  ECR: psdit-k8s-banking-app                   │
│  AWS Load Balancer Controller (IRSA)         │
│  NGINX Ingress  ->  Network Load Balancer    │
│  cert-manager, Rancher                        │
│  Prometheus + Grafana                         │
│  ExternalDNS (IRSA)                           │
│  Banking microservices                        │
└──────────────────────────────────────────────┘
```

Key design rules:

- The domain, hosted zone and name-server delegation **never move**. They stay in the Main account.
- The EKS cluster and all workloads live in the Builder account.
- `psditconsulting.online` DNS records point at the Builder account's NLB.
- Only narrow, purpose-built IAM roles cross the account boundary. Never copy Root-account
  root-user access keys into Kubernetes or Terraform.

---

## 2. Fixed values and account map

| Setting | Value |
|---|---|
| Main / Root DNS account | `101257774115` |
| Main account IAM user | `aws-main-account` (AdministratorAccess) |
| Main cross-account role | `TerraformRootDnsRole` |
| Main CLI profile | `root-dns` |
| Builder ID account | `298521811218` |
| Builder IAM user | `AWS-BuilderID-User` (AdministratorAccess) |
| Builder CLI profile | `default` |
| Region | `eu-north-1` (Stockholm) |
| Domain | `psditconsulting.online` |
| Hosted zone ID | `Z05928312YPBSMAGGV2UW` |
| EKS cluster | `psdit-k8s-banking-eks` |
| Kubernetes version | `1.36` |
| ECR repository | `psdit-k8s-banking-app` |
| Main state bucket | `psdit-k8s-banking-tfstate-101257774115-eu-north-1` |
| Builder state bucket | `psdit-k8s-banking-tfstate-298521811218-eu-north-1` |
| Main state key | `route53-iam/terraform.tfstate` |
| Builder state key | `eks-cluster/terraform.tfstate` |
| ExternalDNS Root state key | `externaldns-root/terraform.tfstate` |
| ExternalDNS Builder state key | `externaldns-builder/terraform.tfstate` |

Authoritative name servers for the hosted zone (do not change them):

```text
ns-365.awsdns-45.com
ns-1586.awsdns-06.co.uk
ns-1105.awsdns-10.org
ns-671.awsdns-19.net
```

### Component versions

| Component | Version used here | Notes |
|---|---|---|
| Terraform | `>= 1.10.0` | required for S3 native lockfiles (`use_lockfile = true`) |
| AWS provider | `~> 6.0` | pinned in each `versions.tf` |
| EKS Kubernetes | `1.36` | set in `builder-account/eks.tf` |
| AWS Load Balancer Controller chart | `3.7.1` | Terraform variable `aws_load_balancer_controller_chart_version` |
| ExternalDNS chart | `1.23.0` | Terraform variable `chart_version` |
| cert-manager | current stable | installs CRDs with `crds.enabled=true` |
| NGINX Ingress | current stable | primary controller in this repo |
| Traefik | current chart (for example `39.x`) | alternative controller |
| Rancher | current stable (`2.15.x` at time of writing) | `rancher-latest` repo |

Pin chart and provider versions explicitly for production. The Terraform code already pins
where it matters; the `helm upgrade --install` commands below use the repositories' current
stable charts.

---

## 3. Repository layout

```text
aws-route53-eks-terraform/
├── README.md                     # this master runbook
├── PLATFORM-ACCESS.md            # Rancher/Prometheus/Grafana Ingress + DNS details
├── main-account/                 # Route 53 lookup + optional record
│   ├── README.md
│   ├── main.tf
│   ├── variables.tf
│   ├── versions.tf
│   └── route53-read-policy.json
├── builder-account/              # VPC, EKS, ECR, AWS Load Balancer Controller
│   ├── README.md
│   ├── network.tf
│   ├── eks.tf
│   ├── iam.tf
│   ├── ecr.tf
│   └── aws-load-balancer-controller-policy.json
├── externaldns/                  # cross-account DNS automation (IRSA)
│   ├── README.md
│   ├── root-account/             # Root IAM role/policy for ExternalDNS
│   └── builder-account/          # Builder IRSA role + Helm release
├── github-repository/            # optional: creates the GitHub repo
└── *.json / *.yaml               # Route 53 change batches and Ingress manifests
```

The root-level `*-dns.json` and `*-ingress.yaml` files are the manual DNS and Ingress
manifests used in Phases 5–8.

---

## 4. Workstation prerequisites

Install and verify these on Ubuntu/WSL:

```bash
terraform version          # >= 1.10.0 (S3 native lockfiles)
aws --version              # AWS CLI v2
kubectl version --client
helm version
docker version
openssl version
```

Useful extras:

```bash
sudo apt update
sudo apt install -y unzip jq dnsutils
```

Find your current public IP (needed for the EKS API allow-list):

```bash
curl -4 https://checkip.amazonaws.com
```

> Security: the local `builder-account/terraform.tfvars` currently allows
> `0.0.0.0/0` to the Kubernetes API. Replace it with `YOUR.PUBLIC.IP/32` before applying.
> If your IP changes, update the allow-list and re-apply.

---

## 5. Phase 0 — AWS CLI profiles and cross-account IAM

Do this once. It creates the trust path that lets the Builder account manage DNS in the
Main account without exchanging long-lived Root credentials.

> **IAM user vs IAM role.** `aws-main-account` and `AWS-BuilderID-User` are IAM *users*, not
> roles. Giving both `AdministratorAccess` does not create cross-account access by itself.
> Cross-account access requires a role in the target account with a trust policy that names
> the source identity, plus permission for the source identity to call `sts:AssumeRole`.
>
> **Never create or use Root-user access keys.** Use IAM users/roles and short-lived assumed
> role credentials.

### 5.1 Confirm both identities

```bash
aws sts get-caller-identity --profile default
# Expected Account: 298521811218 (AWS-BuilderID-User)
```

The Main account is reached by assuming a role, so its profile is created after the role
exists (step 5.4).

### 5.2 Create `TerraformRootDnsRole` in the Main account

In the AWS Console while signed in to **`101257774115`**:

1. IAM → Roles → **Create role**.
2. Trusted entity type: **Custom trust policy**.
3. Paste this trust policy (this is a *trust* policy, not a permissions policy — it must be
   entered in the role's "Trust relationships", where the `Principal` element is valid):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::298521811218:user/AWS-BuilderID-User"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
```

4. Name the role `TerraformRootDnsRole` and create it. Do **not** attach
   `AdministratorAccess`.

### 5.3 Attach the Route 53 permission policy

On `TerraformRootDnsRole` → Permissions → **Add permissions → Create inline policy** →
JSON. Name it `Route53HostedZoneManagementPolicy`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ManageSpecificHostedZone",
      "Effect": "Allow",
      "Action": [
        "route53:GetHostedZone",
        "route53:ListResourceRecordSets",
        "route53:ChangeResourceRecordSets"
      ],
      "Resource": "arn:aws:route53:::hostedzone/Z05928312YPBSMAGGV2UW"
    },
    {
      "Sid": "ReadRoute53Changes",
      "Effect": "Allow",
      "Action": ["route53:GetChange"],
      "Resource": "arn:aws:route53:::change/*"
    },
    {
      "Sid": "DiscoverHostedZones",
      "Effect": "Allow",
      "Action": [
        "route53:ListHostedZones",
        "route53:ListHostedZonesByName"
      ],
      "Resource": "*"
    }
  ]
}
```

### 5.4 Attach the Terraform state-bucket policy

Still on `TerraformRootDnsRole` → Permissions → **Add permissions → Create inline policy** →
JSON. Name it `TerraformStateBucketPolicy`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "CreateTerraformStateBucket",
      "Effect": "Allow",
      "Action": ["s3:CreateBucket"],
      "Resource": "arn:aws:s3:::psdit-k8s-banking-tfstate-101257774115-eu-north-1"
    },
    {
      "Sid": "ManageTerraformStateBucket",
      "Effect": "Allow",
      "Action": [
        "s3:GetBucketLocation",
        "s3:ListBucket",
        "s3:GetBucketVersioning",
        "s3:PutBucketVersioning",
        "s3:GetEncryptionConfiguration",
        "s3:PutEncryptionConfiguration",
        "s3:GetBucketPublicAccessBlock",
        "s3:PutBucketPublicAccessBlock",
        "s3:GetBucketOwnershipControls",
        "s3:PutBucketOwnershipControls"
      ],
      "Resource": "arn:aws:s3:::psdit-k8s-banking-tfstate-101257774115-eu-north-1"
    },
    {
      "Sid": "ManageTerraformStateObjects",
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
      "Resource": "arn:aws:s3:::psdit-k8s-banking-tfstate-101257774115-eu-north-1/*"
    }
  ]
}
```

### 5.5 Create the `root-dns` CLI profile

The Builder `default` profile is the source identity; it assumes the Main role.

```bash
aws configure set role_arn arn:aws:iam::101257774115:role/TerraformRootDnsRole --profile root-dns
aws configure set source_profile default --profile root-dns
aws configure set region eu-north-1 --profile root-dns
aws configure set role_session_name TerraformDNSSetup --profile root-dns
```

### 5.6 Verify cross-account access

```bash
aws sts get-caller-identity --profile root-dns
```

Expected:

```json
{
  "Account": "101257774115",
  "Arn": "arn:aws:sts::101257774115:assumed-role/TerraformRootDnsRole/TerraformDNSSetup"
}
```

Then verify the hosted zone and records:

```bash
aws route53 get-hosted-zone \
  --id Z05928312YPBSMAGGV2UW \
  --profile root-dns

aws route53 list-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --profile root-dns
```

You should see the existing `NS` and `SOA` records only. Do not delete them.

> If `root-dns` fails with an expired-session error, re-authenticate the `default` profile
> first, then retry.

---

## 6. Phase 1 — Terraform state buckets

Each account stores its own Terraform state in its own S3 bucket. Both buckets must exist
**before** `terraform init` on the corresponding root module.

Bucket settings applied to both:

- Versioning enabled (recover previous state)
- All four public-access blocks enabled
- SSE-S3 encryption (`AES256`)
- `BucketOwnerEnforced` ownership

### 6.1 Main account bucket

```bash
aws s3api create-bucket \
  --bucket psdit-k8s-banking-tfstate-101257774115-eu-north-1 \
  --region eu-north-1 \
  --create-bucket-configuration LocationConstraint=eu-north-1 \
  --profile root-dns

aws s3api put-bucket-versioning \
  --bucket psdit-k8s-banking-tfstate-101257774115-eu-north-1 \
  --versioning-configuration Status=Enabled \
  --profile root-dns

aws s3api put-public-access-block \
  --bucket psdit-k8s-banking-tfstate-101257774115-eu-north-1 \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true \
  --profile root-dns

aws s3api put-bucket-encryption \
  --bucket psdit-k8s-banking-tfstate-101257774115-eu-north-1 \
  --server-side-encryption-configuration '{
    "Rules": [{
      "ApplyServerSideEncryptionByDefault": {"SSEAlgorithm": "AES256"},
      "BucketKeyEnabled": false
    }]
  }' \
  --profile root-dns

aws s3api put-bucket-ownership-controls \
  --bucket psdit-k8s-banking-tfstate-101257774115-eu-north-1 \
  --ownership-controls '{
    "Rules": [{"ObjectOwnership": "BucketOwnerEnforced"}]
  }' \
  --profile root-dns
```

### 6.2 Builder account bucket

```bash
aws s3api create-bucket \
  --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 \
  --region eu-north-1 \
  --create-bucket-configuration LocationConstraint=eu-north-1 \
  --profile default

aws s3api put-bucket-versioning \
  --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 \
  --versioning-configuration Status=Enabled \
  --profile default

aws s3api put-public-access-block \
  --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true \
  --profile default

aws s3api put-bucket-encryption \
  --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 \
  --server-side-encryption-configuration '{
    "Rules": [{
      "ApplyServerSideEncryptionByDefault": {"SSEAlgorithm": "AES256"},
      "BucketKeyEnabled": false
    }]
  }' \
  --profile default

aws s3api put-bucket-ownership-controls \
  --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 \
  --ownership-controls '{
    "Rules": [{"ObjectOwnership": "BucketOwnerEnforced"}]
  }' \
  --profile default
```

### 6.3 Verify both buckets

```bash
for BUCKET in \
  psdit-k8s-banking-tfstate-101257774115-eu-north-1 \
  psdit-k8s-banking-tfstate-298521811218-eu-north-1; do
  PROFILE=$([ "$BUCKET" = "psdit-k8s-banking-tfstate-101257774115-eu-north-1" ] && echo root-dns || echo default)
  echo "=== $BUCKET ($PROFILE) ==="
  aws s3api get-bucket-versioning          --bucket "$BUCKET" --profile "$PROFILE"
  aws s3api get-public-access-block        --bucket "$BUCKET" --profile "$PROFILE"
  aws s3api get-bucket-encryption          --bucket "$BUCKET" --profile "$PROFILE"
  aws s3api get-bucket-ownership-controls  --bucket "$BUCKET" --profile "$PROFILE"
done
```

Expected: `Enabled`, all four `true`, `AES256`, `BucketOwnerEnforced`.

---

## 7. Phase 2 — Main account Route 53 Terraform

Detailed notes: [`main-account/README.md`](main-account/README.md)

This root module looks up the existing hosted zone and can optionally manage one DNS
record. It does **not** recreate `TerraformRootDnsRole`.

```bash
cd main-account
cp terraform.tfvars.example terraform.tfvars

aws sts get-caller-identity --profile root-dns
terraform init
terraform validate
terraform plan
terraform apply
```

The initial plan only reads the hosted zone (`manage_dns_record = false`). To let Terraform
manage one record, set in `terraform.tfvars`:

```hcl
manage_dns_record = true
record_name       = "jenkins"
record_type       = "A"
record_values     = ["203.0.113.10"]
record_ttl        = 300
```

Then `terraform plan` and inspect the record before applying.

Most DNS records in this project are managed with explicit AWS CLI `UPSERT` change batches
(Phase 5) or by ExternalDNS (Phase 9), so keep `manage_dns_record = false` unless you
deliberately want Terraform to own a record.

---

## 8. Phase 3 — Builder account VPC, EKS, ECR and Load Balancer Controller

Detailed notes: [`builder-account/README.md`](builder-account/README.md)

### 8.1 Configure variables

```bash
cd builder-account
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` and set at minimum:

```hcl
cluster_endpoint_public_access_cidrs = ["YOUR.PUBLIC.IP/32"]
```

Confirm the Builder identity and the state bucket:

```bash
aws sts get-caller-identity --profile default
aws s3api head-bucket \
  --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 \
  --profile default
```

### 8.2 Initialize and validate

```bash
terraform init
terraform fmt -recursive
terraform validate
```

### 8.3 Apply in two stages

`provider.tf` configures the Kubernetes and Helm providers from the EKS cluster endpoint, so
those providers cannot initialize until the cluster exists. On a **brand-new** account:

**Stage 1 — create the AWS infrastructure and EKS:**

```bash
terraform apply \
  -target=aws_eks_cluster.this \
  -target=aws_eks_node_group.this \
  -target=aws_ecr_repository.app \
  -target=aws_iam_openid_connect_provider.eks
```

**Stage 2 — configure the Kubernetes/Helm providers and install the AWS Load Balancer
Controller:**

```bash
terraform apply
```

> If your Terraform version still tries to configure the Helm/Kubernetes providers during
> Stage 1, temporarily comment out `provider "kubernetes"`, `provider "helm"`, and
> `resource "helm_release" "aws_load_balancer_controller"`, apply Stage 1, then restore them
> and run the full apply. If the cluster already exists, skip both stages and run a normal
> `terraform plan` / `terraform apply`.

### 8.4 Connect kubectl

```bash
aws eks update-kubeconfig \
  --region eu-north-1 \
  --name psdit-k8s-banking-eks \
  --profile default

kubectl get nodes -o wide
kubectl get pods -A
```

### 8.5 What the AWS Load Balancer Controller needs

Terraform already provisions all of the following:

- The cluster OIDC provider and an IRSA role restricted to
  `system:serviceaccount:kube-system:aws-load-balancer-controller`.
- The controller IAM policy (`aws-load-balancer-controller-policy.json`).
- The Helm release `aws-load-balancer-controller` in `kube-system`.
- Subnet tags:
  - public: `kubernetes.io/role/elb=1`
  - private: `kubernetes.io/role/internal-elb=1`
  - both: `kubernetes.io/cluster/psdit-k8s-banking-eks=shared`

Verify the controller:

```bash
kubectl rollout status deployment/aws-load-balancer-controller -n kube-system
kubectl get pods -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller
```

> The `service.beta.kubernetes.io/aws-load-balancer-type: nlb` annotation only works when
> the AWS Load Balancer Controller is installed. The annotation alone does not install it.
> Without the controller, a `type: LoadBalancer` Service gets a Classic ELB.

---

## 9. Phase 4 — Ingress: NGINX (primary) and Traefik (alternative)

### 9.1 NGINX Ingress (implemented in this repo)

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

`EXTERNAL-IP` shows `<pending>` until the controller finishes provisioning the NLB. Once it
is available, `$LB_DNS` looks like:

```text
k8s-ingressn-ingressn-xxxxxxxxxx-xxxxxxxxxxxxxxxx.elb.eu-north-1.amazonaws.com
```

The NLB hostname changes if the Service is recreated. Every DNS record below must then be
updated to the new value.

### 9.2 Traefik alternative

The community NGINX Ingress Controller reached end of life in March 2026, and current
Rancher EKS guidance points to Traefik. Use **one** controller per cluster. If you choose
Traefik instead of NGINX:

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

Then:

- Change every `ingressClassName: nginx` to `ingressClassName: traefik` in
  `app-ingress.yaml`, `rancher-ingress.yaml`, `prometheus-ingress.yaml`,
  `grafana-ingress.yaml`.
- Change the cert-manager solver class in `letsencrypt-prod.yaml` to `traefik`.
- Install Rancher with `--set ingress.ingressClassName=traefik` and
  `--set letsEncrypt.ingress.class=traefik`.
- Retrieve the Traefik NLB hostname from `kubectl get svc traefik -n traefik` and use it in
  place of `$LB_DNS` everywhere below.

Do not run both NGINX and Traefik as default IngressClass.

---

## 10. Phase 5 — Manual DNS records and the demo application

### 10.1 Point a hostname at the NLB (Root account)

The `*-dns.json` files in the repository contain an example NLB hostname. Refresh the value
with your current `$LB_DNS` before applying. Example for `app.psditconsulting.online`:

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

Repeat with `rancher-dns.json`, `prometheus-dns.json`, `grafana-dns.json` after updating
their `Value` fields. Check a change reached `INSYNC`:

```bash
aws route53 get-change --id /change/CHANGE_ID --profile root-dns
```

> Use a `CNAME` for subdomains that point at the NLB DNS name. Do not hard-code NLB IP
> addresses; they can change. A Route 53 Alias `A` record is also possible when you manage
> the record in the same account as the load balancer, but a cross-account `CNAME` is the
> simplest option.

### 10.2 Deploy the demo NGINX web server

```bash
kubectl create namespace demo-app
kubectl create deployment nginx-demo --image=nginx --namespace=demo-app
kubectl expose deployment nginx-demo --port=80 --target-port=80 --namespace=demo-app
```

For the first HTTP-only test, save an Ingress without TLS as `demo-ingress-http.yaml`:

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
kubectl get pods -n demo-app
```

Verify DNS and routing:

```bash
nslookup app.psditconsulting.online
dig +short app.psditconsulting.online
curl -I http://app.psditconsulting.online
```

The repository `app-ingress.yaml` already requests a TLS certificate via
`cert-manager.io/cluster-issuer: letsencrypt-prod`. Apply it after Phase 6, or use the
HTTP-only version first.

---

## 11. Phase 6 — HTTPS with cert-manager and Let's Encrypt

```bash
helm repo add jetstack https://charts.jetstack.io
helm repo update jetstack

helm upgrade --install cert-manager jetstack/cert-manager \
  --namespace cert-manager \
  --create-namespace \
  --set crds.enabled=true

kubectl rollout status deployment/cert-manager -n cert-manager
```

Edit `letsencrypt-prod.yaml` and replace the email with one you monitor, then apply:

```bash
kubectl apply -f letsencrypt-prod.yaml
kubectl get clusterissuer letsencrypt-prod
```

Wait for `READY=True`. Then apply the TLS Ingress (the repo `app-ingress.yaml`):

```bash
kubectl apply -f app-ingress.yaml
kubectl get certificate -n demo-app
kubectl describe certificate app-tls -n demo-app
curl -I https://app.psditconsulting.online
```

HTTP-01 validation requires the hostname to resolve to the NLB and port 80 to reach NGINX
(or Traefik). If issuance fails, inspect the `Certificate`, `Order`, `Challenge` resources
and the cert-manager logs.

---

## 12. Phase 7 — Rancher

Prerequisite: `rancher.psditconsulting.online` must resolve to the NLB. Create the CNAME
first (Phase 5 / `rancher-dns.json`).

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

Replace `YOUR_EMAIL_ADDRESS`. The Rancher chart creates its own `Issuer` named `rancher` in
`cattle-system`; it does not use `letsencrypt-prod`.

Verify and get the bootstrap password:

```bash
kubectl rollout status deployment/rancher -n cattle-system
kubectl get issuer rancher -n cattle-system
kubectl get ingress -n cattle-system

kubectl get secret bootstrap-secret -n cattle-system \
  -o go-template='{{.data.bootstrapPassword|base64decode}}{{"\n"}}'
```

Open `https://rancher.psditconsulting.online`, log in with the bootstrap password, and set a
permanent administrator password.

---

## 13. Phase 8 — Prometheus and Grafana

Full detail: [`PLATFORM-ACCESS.md`](PLATFORM-ACCESS.md)

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update prometheus-community

helm upgrade --install kube-prometheus-stack \
  prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --create-namespace \
  --set grafana.adminPassword='REPLACE_WITH_A_STRONG_PASSWORD'

kubectl get pods -n monitoring
kubectl get svc -n monitoring
```

Apply the Ingresses after the Services exist and the DNS records point at the NLB:

```bash
kubectl apply -f prometheus-ingress.yaml
kubectl apply -f grafana-ingress.yaml
kubectl get ingress -A
```

Retrieve the Grafana admin password:

```bash
kubectl get secret kube-prometheus-stack-grafana -n monitoring \
  -o jsonpath='{.data.admin-password}' | base64 -d
printf '\n'
```

> Prometheus has no built-in authentication. Do not expose it publicly without basic auth,
> network restrictions, or another access control layer. See `PLATFORM-ACCESS.md`.

---

## 14. Phase 9 — ExternalDNS cross-account automation

Full detail: [`externaldns/README.md`](externaldns/README.md)

Once manual DNS works, ExternalDNS can create/update records from Kubernetes Ingresses. It
uses **IRSA** in the Builder account and assumes a dedicated **`ExternalDNSRoute53Role`** in
the Root account. This role is separate from `TerraformRootDnsRole`.

### 14.1 Architecture

```text
Ingress (Builder EKS)
   |
   v
external-dns pod  --IRSA-->  Builder role: external-dns-irsa-role
                                  | sts:AssumeRole (ExternalId)
                                  v
                          Root role: ExternalDNSRoute53Role
                                  | Route 53 (zone Z05928312YPBSMAGGV2UW only)
                                  v
                          psditconsulting.online records
```

### 14.2 Generate one External ID

```bash
openssl rand -hex 24
```

Use the **same** value in both `terraform.tfvars` files. Do not regenerate between applies.
Treat it as a secret.

### 14.3 Grant the Root Terraform identity IAM permissions

`TerraformRootDnsRole` currently has Route 53 + S3 permissions only. To let it create the
ExternalDNS IAM role and policy, attach this additional inline policy (name it
`ExternalDNSRootTerraformIamPolicy`):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ManageExternalDNSRole",
      "Effect": "Allow",
      "Action": [
        "iam:CreateRole",
        "iam:GetRole",
        "iam:DeleteRole",
        "iam:UpdateAssumeRolePolicy",
        "iam:TagRole",
        "iam:UntagRole",
        "iam:ListRolePolicies",
        "iam:GetRolePolicy",
        "iam:PutRolePolicy",
        "iam:DeleteRolePolicy",
        "iam:ListAttachedRolePolicies",
        "iam:AttachRolePolicy",
        "iam:DetachRolePolicy"
      ],
      "Resource": "arn:aws:iam::101257774115:role/ExternalDNSRoute53Role"
    },
    {
      "Sid": "ManageExternalDNSPolicy",
      "Effect": "Allow",
      "Action": [
        "iam:CreatePolicy",
        "iam:GetPolicy",
        "iam:DeletePolicy",
        "iam:CreatePolicyVersion",
        "iam:GetPolicyVersion",
        "iam:DeletePolicyVersion",
        "iam:ListPolicyVersions",
        "iam:TagPolicy",
        "iam:UntagPolicy"
      ],
      "Resource": "arn:aws:iam::101257774115:policy/ExternalDNSRoute53Policy"
    }
  ]
}
```

Alternative: set `aws_profile` in `externaldns/root-account/terraform.tfvars` to a Root
account profile that already has IAM administration. The S3 backend still uses `root-dns`.

### 14.4 Apply the Root module

```bash
cd externaldns/root-account
cp terraform.tfvars.example terraform.tfvars
# set external_id to the generated value

terraform init
terraform validate
terraform plan
terraform apply
```

This creates `ExternalDNSRoute53Policy` and `ExternalDNSRoute53Role`, trusting
`arn:aws:iam::298521811218:role/external-dns-irsa-role` with the External ID.

### 14.5 Apply the Builder module

```bash
cd ../builder-account
cp terraform.tfvars.example terraform.tfvars
# set the SAME external_id
# set cluster_name = "psdit-k8s-banking-eks"

terraform init
terraform validate
terraform plan
terraform apply
```

This creates the Builder IRSA role `external-dns-irsa-role`, a policy allowing
`sts:AssumeRole` on the Root role, the `external-dns` namespace/service account, and the
ExternalDNS Helm release. It passes `--aws-assume-role`, `--aws-assume-role-external-id`,
`--aws-zone-type=public`, and `--zone-id-filter=/hostedzone/Z05928312YPBSMAGGV2UW`.

### 14.6 Verify

```bash
kubectl get sa external-dns -n external-dns -o yaml
kubectl get pods -n external-dns
kubectl logs deployment/external-dns -n external-dns --tail=100
helm get values external-dns -n external-dns
```

Confirm there are no `WebIdentityErr`, `AccessDenied`, `AssumeRole`, or
`failed to list hosted zones` errors.

Optional test Ingress:

```bash
# In externaldns/builder-account/terraform.tfvars:
#   create_test_resources = true
terraform apply
```

Then verify in the Root account:

```bash
aws route53 list-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --profile root-dns \
  --query "ResourceRecordSets[?contains(Name, 'test.psditconsulting.online')]" \
  --output table
```

You should see the record plus its TXT ownership record.

### 14.7 Hand over the manually created records

ExternalDNS normally creates an `A`/alias record for an Ingress-backed NLB. A `CNAME` and an
`A` record cannot coexist at the same name. In a maintenance window:

1. Confirm ExternalDNS is running with the correct permissions.
2. Confirm the Ingress is visible to ExternalDNS.
3. Delete the manual `CNAME` record.
4. Let ExternalDNS create the alias/A record.
5. Verify the TXT ownership record and the new record.

The module uses `policy = "upsert-only"`, so ExternalDNS creates and updates records but
does not delete them when Kubernetes resources disappear.

---

## 15. Phase 10 — Banking application images and deployment

After the platform is verified:

```bash
aws ecr get-login-password --region eu-north-1 --profile default \
  | docker login --username AWS --password-stdin \
    298521811218.dkr.ecr.eu-north-1.amazonaws.com
```

Build and push the images to the `psdit-k8s-banking-app` repository (or one repository per
service), then deploy the Services and Ingresses. Suggested hostnames:

| Service | Hostname |
|---|---|
| Frontend | `app.psditconsulting.online` |
| API gateway | `api.psditconsulting.online` |
| Rancher | `rancher.psditconsulting.online` |
| Grafana | `grafana.psditconsulting.online` |
| Prometheus | `prometheus.psditconsulting.online` |

Add CI/CD only after the manual deployment and DNS flow is verified.

---

## 16. Costs

Billable resources include:

- EKS control plane (hourly)
- EC2 worker nodes (two `m7i-flex.large` by default)
- NAT Gateway (hourly + data processing)
- NLBs and data processing
- EBS volumes
- CloudWatch logs and data transfer

For a lab: keep one NAT Gateway, two workers, and one ingress NLB. Destroy temporary
workloads and idle infrastructure when finished.

---

## 17. Teardown

Order matters:

```bash
# ExternalDNS automation
cd externaldns/builder-account && terraform destroy
cd ../root-account && terraform destroy

# Builder infrastructure
cd ../../builder-account && terraform plan -destroy && terraform destroy

# Optional: the Main account DNS project (only if it manages a record)
cd ../main-account && terraform destroy
```

Then delete the Ingress/DNS records if they were created manually. Do **not** delete:

- The Route 53 hosted zone `psditconsulting.online`
- Its `NS` / `SOA` records
- The name-server delegation at the registrar

Deleting Terraform state buckets is optional; keep them if you want to preserve history.
Because ExternalDNS uses `upsert-only`, destroying the Helm release does not remove DNS
records it created; delete those records explicitly if required.

---

## 18. Troubleshooting

| Symptom | What to check |
|---|---|
| `root-dns` says session expired | Re-authenticate the `default` profile; `root-dns` uses it as source |
| `TerraformRootDnsRole` AccessDenied on S3 | Confirm `TerraformStateBucketPolicy` is attached and the bucket name matches |
| `terraform init` cannot find the bucket | Create the correct bucket first (Phase 1); check region and profile in `versions.tf` |
| `terraform plan` fails reading EKS cluster | Apply Stage 1 first (Phase 3); the Kubernetes/Helm providers need an existing cluster |
| EKS nodes not joining | Private subnet route to NAT, node IAM role, security groups |
| NGINX `EXTERNAL-IP` stays `<pending>` | AWS Load Balancer Controller not ready, subnet tags missing, IAM policy/IRSA wrong |
| `aws-load-balancer-type` annotation does nothing | Controller is not installed; the annotation alone does not install it |
| DNS does not resolve | Route 53 change not `INSYNC`, wrong hosted zone ID, negative caching |
| Certificate stays `False` | DNS not resolving to NLB, port 80 blocked, issuer class mismatch |
| Rancher Ingress has no address | Ingress class not set; install with `ingress.ingressClassName=nginx`/`traefik` |
| ExternalDNS `AccessDenied` | Root trust policy, External ID, Builder role ARN, or Route 53 actions in the ExternalDNS policy |
| ExternalDNS creates nothing | `sources`, `domainFilters`, `zone-id-filter`, Ingress class/status, TXT ownership |
| Grafana unreachable | Service name/port, Ingress namespace, TLS secret |

For ExternalDNS, the Root policy created by `externaldns/root-account/main.tf` includes
`ChangeResourceRecordSets`, `ListResourceRecordSets`, `GetHostedZone`, `GetChange`,
`ListHostedZones`, and `ListHostedZonesByName`. If you extend ExternalDNS beyond Ingress
records, review its AWS provider permissions before adding actions.

---

## 19. Reference links

- [Rancher installation on Amazon EKS](https://ranchermanager.docs.rancher.com/getting-started/installation-and-upgrade/install-upgrade-on-a-kubernetes-cluster/rancher-on-amazon-eks)
- [AWS Load Balancer Controller](https://kubernetes-sigs.github.io/aws-load-balancer-controller/)
- [Terraform AWS EKS module](https://registry.terraform.io/modules/terraform-aws-modules/eks/aws/latest)
- [Terraform AWS VPC module](https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws/latest)
- [ExternalDNS AWS provider](https://kubernetes-sigs.github.io/external-dns/latest/docs/tutorials/aws/)
- [cert-manager](https://cert-manager.io/docs/)
- [Traefik Helm chart](https://github.com/traefik/traefik-helm-chart)
- [Rancher Kubernetes compatibility](https://www.suse.com/suse-rancher/support-matrix/all-supported-versions/)
