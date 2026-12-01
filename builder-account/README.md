# Builder ID account — VPC, EKS and ECR

Account: `298521811218`  
CLI profile: `default`  
Region: `eu-north-1`  
Cluster: `psdit-k8s-banking-eks`

This project creates a two-AZ VPC with public and private subnets, an internet gateway, one optional NAT Gateway, an EKS cluster with a managed private worker node group, the required EKS IAM roles/policies, CloudWatch control-plane logs, and a private ECR repository with image scanning and a lifecycle policy.

## Two-account architecture

- **Builder account (`298521811218`, profile `default`)** runs this project's VPC, EKS cluster, worker nodes, ECR repositories, AWS Load Balancer Controller, NGINX Ingress, and application workloads.
- **Root DNS account (`101257774115`, profile `root-dns`)** owns the public `psditconsulting.online` hosted zone (`Z05928312YPBSMAGGV2UW`) and its DNS records.

Keep the existing hosted-zone name-server delegation unchanged. This Terraform project manages Builder-account resources; use the authorized `root-dns` identity for Route 53 changes. Never use Root-account root-user access keys. The current cluster name is `psdit-k8s-banking-eks`; older names such as `liontech-finance-eks` and `rancher-demo-eks` are historical examples.

Keep the Main and Builder Terraform roots and S3 state separate. This folder uses only the Builder backend; initialize any Main-account DNS or IAM Terraform configuration with its own backend and the `root-dns` identity.

## Before you initialize

1. Confirm `aws sts get-caller-identity --profile default` reports account `298521811218`.
2. Confirm Terraform is version 1.10.0 or newer.
3. Copy the example variables file and edit it:

   ```bash
   cp terraform.tfvars.example terraform.tfvars
   ```

4. Replace `cluster_endpoint_public_access_cidrs` with your real public IP in `/32` notation. The example `203.0.113.10/32` is a documentation address and will not allow your workstation access. Do not expose the Kubernetes API to `0.0.0.0/0`.
5. Review the NAT Gateway, EKS, and EC2 costs. NAT Gateway is enabled by default; one EKS cluster and two `m7i-flex.large` nodes are provisioned by default.
6. Confirm the Builder state bucket already exists before initializing the backend. Do not recreate it:

   ```bash
   aws s3api head-bucket \
     --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 \
     --profile default
   ```

   Verify the existing security settings before relying on them:

   ```bash
   aws s3api get-bucket-versioning --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 --profile default
   aws s3api get-public-access-block --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 --profile default
   aws s3api get-bucket-encryption --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 --profile default
   aws s3api get-bucket-ownership-controls --bucket psdit-k8s-banking-tfstate-298521811218-eu-north-1 --profile default
   ```

   Expected: versioning `Enabled`, all four public-access-block settings `true`, SSE-S3 (`AES256`), and `BucketOwnerEnforced`. Do not recreate an existing bucket.

## Initialize, validate and plan

```bash
aws sts get-caller-identity --profile default
terraform version
terraform init
terraform fmt -recursive
terraform validate
terraform plan
```

Read the entire plan. Do not apply until the account, region, CIDRs, public endpoint CIDRs, and expected resources are correct.

```bash
terraform apply
```

## Configure kubectl

```bash
aws eks update-kubeconfig \
  --region eu-north-1 \
  --name psdit-k8s-banking-eks \
  --profile default

kubectl get nodes
kubectl get pods -A
```

## Install AWS Load Balancer Controller before NGINX Ingress

The Terraform configuration creates the cluster OIDC provider, an IAM role restricted to the controller's `kube-system` service account, and the controller IAM policy. The policy is the [upstream policy for AWS Load Balancer Controller v2.14.1](https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/v2.14.1/docs/install/iam_policy.json). The public and private subnets are already tagged for load-balancer discovery.

After Terraform has been applied and `kubectl` is configured, install the controller first. Run the Helm command from the initialized `builder-account` directory and the same Terraform backend/workspace used to create the cluster. The role ARN output is available only after applying the IAM changes. If you are installing from a separate host, retrieve the outputs from that Terraform environment and provide the values directly to Helm.

```bash
helm repo add eks https://aws.github.io/eks-charts
helm repo update eks

helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --namespace kube-system \
  --set clusterName="$(terraform output -raw eks_cluster_name)" \
  --set region=eu-north-1 \
  --set vpcId="$(terraform output -raw vpc_id)" \
  --set serviceAccount.create=true \
  --set serviceAccount.name=aws-load-balancer-controller \
  --set-string 'serviceAccount.annotations.eks\.amazonaws\.com/role-arn='"$(terraform output -raw aws_load_balancer_controller_role_arn)" \
  --version 1.14.0
```

Wait for the controller to become ready before installing NGINX Ingress:

```bash
kubectl rollout status deployment/aws-load-balancer-controller -n kube-system
```

Then install NGINX Ingress. The controller handles provisioning the NLB for its `LoadBalancer` service:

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

Wait for the NGINX controller and its NLB service:

```bash
kubectl rollout status deployment/ingress-nginx-controller -n ingress-nginx
kubectl get service ingress-nginx-controller -n ingress-nginx
```

Once `EXTERNAL-IP` shows the NLB hostname, capture it:

```bash
LB_DNS="$(kubectl get service ingress-nginx-controller -n ingress-nginx \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
printf '%s\n' "$LB_DNS"
```

If `LB_DNS` is empty, wait for the AWS Load Balancer Controller to finish provisioning the NLB, then retry.

When upgrading the controller chart, update `aws-load-balancer-controller-policy.json` from the matching upstream controller release as well.

## Point the Root Route 53 zone to the EKS ingress

The public hosted zone stays in the Root DNS account; EKS, NGINX, and the NLB stay in the Builder account. For this setup:

- Root DNS account: `101257774115`
- Hosted zone: `psditconsulting.online` (`Z05928312YPBSMAGGV2UW`)
- Builder account: `298521811218`
- Region: `eu-north-1`

Keep the hosted zone's existing name servers unchanged. First verify the `root-dns` profile is configured for the Root DNS account and has permission to update this hosted zone:

```bash
aws sts get-caller-identity --profile root-dns
```

Confirm the returned account is `101257774115`. Create a CNAME for the application subdomain pointing at the NLB hostname:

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

For other services, repeat the UPSERT with the relevant hostname (for example, `rancher.psditconsulting.online`) after its Ingress is configured. Let's Encrypt HTTP-01 validation requires the hostname to resolve to this NLB and for HTTP traffic on port 80 to reach NGINX.

## Verify application routing

Deploy a small test app and expose it inside Kubernetes:

```bash
kubectl create namespace demo-app
kubectl create deployment nginx-demo --image=nginx --namespace=demo-app
kubectl expose deployment nginx-demo --port=80 --target-port=80 --namespace=demo-app
```

Create `app-ingress.yaml`:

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

Apply and test after DNS has propagated:

```bash
kubectl apply -f app-ingress.yaml
kubectl get ingress -n demo-app
nslookup app.psditconsulting.online
curl -I http://app.psditconsulting.online
```

Once HTTP routing works, follow-on work can add HTTPS, Rancher, Prometheus/Grafana, ExternalDNS with a dedicated least-privilege cross-account role, and the banking applications from ECR.

## Enable HTTPS with cert-manager

After the public DNS record resolves to the NLB and HTTP traffic reaches the demo Ingress, install cert-manager:

```bash
helm repo add jetstack https://charts.jetstack.io
helm repo update jetstack
helm upgrade --install cert-manager jetstack/cert-manager \
  --namespace cert-manager \
  --create-namespace \
  --set crds.enabled=true

kubectl rollout status deployment/cert-manager -n cert-manager
```

Create `letsencrypt-prod.yaml`, replacing the email with an address you monitor:

```yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-prod
spec:
  acme:
    email: YOUR_EMAIL_ADDRESS
    server: https://acme-v02.api.letsencrypt.org/directory
    privateKeySecretRef:
      name: letsencrypt-prod-account
    solvers:
      - http01:
          ingress:
            ingressClassName: nginx
```

Apply the issuer:

```bash
kubectl apply -f letsencrypt-prod.yaml
```

Update `app-ingress.yaml` to request a certificate:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: nginx-demo-ingress
  namespace: demo-app
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
spec:
  ingressClassName: nginx
  tls:
    - hosts:
        - app.psditconsulting.online
      secretName: app-tls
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

Apply and verify the certificate before using HTTPS:

```bash
kubectl apply -f app-ingress.yaml
kubectl get certificates -n demo-app
kubectl describe certificate app-tls -n demo-app
curl -I https://app.psditconsulting.online
```

The certificate must reach `Ready=True`. If issuance fails, inspect the Certificate, Order, Challenge, and cert-manager logs; also verify DNS resolution and public reachability on port 80.

## Install Rancher

Install Rancher after cert-manager is healthy and `rancher.psditconsulting.online` resolves to the NGINX NLB. The Rancher chart's `ingress.ingressClassName` configures the Rancher Ingress; `letsEncrypt.ingress.class` separately configures the HTTP-01 solver. Set both to `nginx`:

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

Replace the email with an address you monitor. Use a strong Rancher bootstrap credential and handle it through a secure workflow; do not commit it to Terraform or this README. Verify the release and its chart-created Issuer:

```bash
kubectl rollout status deployment/rancher -n cattle-system
kubectl get issuer rancher -n cattle-system
kubectl get ingress -n cattle-system
```

## Remaining platform stages

Follow this order after the demo application works:

1. Deploy Prometheus and Grafana; expose Grafana at `grafana.psditconsulting.online` only after deciding on authentication, TLS, and persistence.
2. If automating DNS, deploy ExternalDNS with a **separate, dedicated cross-account role**, restricted to the hosted zone and `psditconsulting.online`. Configure hosted-zone/domain filters and TXT ownership records. Do not reuse the Terraform role for ExternalDNS.
3. Build and push banking application images to Builder ECR, then deploy them with Kubernetes Services and Ingresses. Use `api.psditconsulting.online` for the API gateway and `app.psditconsulting.online` for the frontend when those services are ready.
4. Add CI/CD after the manual deployment and DNS flow is verified.

## ECR login

After apply, retrieve the repository URL from Terraform output and authenticate Docker:

```bash
aws ecr get-login-password --region eu-north-1 --profile default \
  | docker login --username AWS --password-stdin 298521811218.dkr.ecr.eu-north-1.amazonaws.com
```

The repository name is `psdit-k8s-banking-app` by default.

## Costs and production considerations

EKS, worker nodes, NAT Gateways, NLBs, EBS volumes, and data transfer can incur AWS charges. For production, plan high availability, backups, monitoring retention, persistent storage, upgrades, and disaster recovery rather than relying on demo defaults.

## Destroy

```bash
terraform plan -destroy
terraform destroy
```

Destroying the cluster does not delete the S3 backend bucket or its state history. Ensure workloads and persistent data are backed up before destroying infrastructure.
