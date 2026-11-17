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
5. Review the NAT Gateway, EKS, and EC2 costs. NAT Gateway is enabled by default; one EKS cluster and two `t3.medium` nodes are provisioned by default.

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

## ECR login

After apply, retrieve the repository URL from Terraform output and authenticate Docker:

```bash
aws ecr get-login-password --region eu-north-1 --profile default \
  | docker login --username AWS --password-stdin 298521811218.dkr.ecr.eu-north-1.amazonaws.com
```

The repository name is `psdit-k8s-banking-app` by default.

## What is intentionally not included yet

Rancher, ExternalDNS, AWS Load Balancer Controller, Route 53 cross-account automation from inside Kubernetes, application Helm releases, and application CI/CD are follow-on stages. We should first deploy and verify the network, EKS cluster, node group, and ECR repository.

## Destroy

```bash
terraform plan -destroy
terraform destroy
```

Destroying the cluster does not delete the S3 backend bucket or its state history. Ensure workloads and persistent data are backed up before destroying infrastructure.
