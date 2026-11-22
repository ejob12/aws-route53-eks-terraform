# Builder ID account — VPC, EKS and ECR

Account: `298521811218`  
CLI profile: `default`  
Region: `eu-north-1`  
Cluster: `psdit-k8s-banking-eks`

This project creates a two-AZ VPC with public and private subnets, an internet gateway, one optional NAT Gateway, an EKS cluster with a managed private worker node group, the required EKS IAM roles/policies, CloudWatch control-plane logs, and a private ECR repository with image scanning and a lifecycle policy.

## Before you initialize

1. Confirm `aws sts get-caller-identity --profile default` reports account `298521811218`.
2. Confirm Terraform is version 1.10.0 or newer.
3. Copy the example variables file and edit it:

   ```bash
   cp terraform.tfvars.example terraform.tfvars
   ```

4. Replace `cluster_endpoint_public_access_cidrs` with your real public IP in `/32` notation. The example `203.0.113.10/32` is a documentation address and will not allow your workstation access.
5. Review the NAT Gateway, EKS, and EC2 costs. NAT Gateway is enabled by default; one EKS cluster and two `m7i-flex.large` nodes are provisioned by default.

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

After Terraform has been applied and `kubectl` is configured, install the controller first:

Run the Helm command from the initialized `builder-account` directory and the same Terraform backend/workspace used to create the cluster. The role ARN output is available only after applying the IAM changes. If you are installing from a separate host, retrieve the outputs from that Terraform environment and provide the values directly to Helm.

```bash
helm repo add eks https://aws.github.io/eks-charts
helm repo update eks

helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --namespace kube-system \
  --set clusterName="$(terraform output -raw eks_cluster_name)" \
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

When upgrading the controller chart, update `aws-load-balancer-controller-policy.json` from the matching upstream controller release as well.

## ECR login

After apply, retrieve the repository URL from Terraform output and authenticate Docker:

```bash
aws ecr get-login-password --region eu-north-1 --profile default \
  | docker login --username AWS --password-stdin 298521811218.dkr.ecr.eu-north-1.amazonaws.com
```

The repository name is `psdit-k8s-banking-app` by default.

## What is intentionally not included yet

Rancher, ExternalDNS, Route 53 cross-account automation from inside Kubernetes, application Helm releases, and application CI/CD are follow-on stages. We should first deploy and verify the network, EKS cluster, node group, and ECR repository.

## Destroy

```bash
terraform plan -destroy
terraform destroy
```

Destroying the cluster does not delete the S3 backend bucket or its state history. Ensure workloads and persistent data are backed up before destroying infrastructure.
