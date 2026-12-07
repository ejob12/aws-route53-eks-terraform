# AWS Route 53 + EKS Terraform Workspace

This workspace contains two independent Terraform root modules for two AWS accounts. Open this folder (the folder containing this README) in VS Code.

## Account separation

| Project | AWS account | AWS CLI profile | Region | S3 state bucket |
|---|---:|---|---|---|
| `main-account/` | `101257774115` | `root-dns` | `eu-north-1` | `psdit-k8s-banking-tfstate-101257774115-eu-north-1` |
| `builder-account/` | `298521811218` | `default` | `eu-north-1` | `psdit-k8s-banking-tfstate-298521811218-eu-north-1` |

Each directory is an independent Terraform root module with its own backend and state key. Run Terraform commands from the relevant directory only.

## Prerequisites

- Terraform 1.10.0 or newer (required for native S3 lockfiles via `use_lockfile = true`).
- AWS CLI configured with profiles `root-dns` and `default`.
- The two S3 buckets already exist and have versioning, public-access blocking, SSE-S3 encryption, and BucketOwnerEnforced ownership enabled.
- The `root-dns` profile must assume `TerraformRootDnsRole` in account `101257774115` and have permissions to read the hosted zone, manage the intended DNS records, and read/write/list/delete objects in its state bucket (including `.tflock` objects).
- The `default` profile must be authorized in account `298521811218` to create VPC, EC2 networking, EKS, ECR, IAM roles/policies, CloudWatch log groups, and to read/write/list/delete objects in its state bucket (including `.tflock` objects). IAM role creation may require `iam:PassRole`.

Check the CLI identities before applying:

```bash
aws sts get-caller-identity --profile root-dns
aws sts get-caller-identity --profile default
terraform version
```

Expected AWS account IDs: `101257774115` for `root-dns`, and `298521811218` for `default`.

## Important: cost and access considerations

The Builder project creates billable resources, including an EKS control plane, EC2 worker nodes, an Elastic IP, and a NAT Gateway. NAT Gateway and EKS charges can continue even when workloads are idle. Review the plan and current AWS pricing before applying. The default worker node group uses two `t3.medium` instances. The NAT Gateway is enabled by default to provide private worker nodes with outbound access; set `enable_nat_gateway = false` only if you understand that private nodes may then lack internet egress unless you provide another route.

The EKS API endpoint is public by default so that you can administer the cluster from your workstation. Restrict `cluster_endpoint_public_access_cidrs` to your current public IP in CIDR notation (for example, `203.0.113.10/32`) before applying in a real environment. Do not leave `0.0.0.0/0` in production.

## Project 1: Main account — Route 53

The hosted zone already exists. This project looks it up by its known hosted-zone ID and can optionally manage one A record. It deliberately does not recreate the existing `TerraformRootDnsRole`, which is already used by the `root-dns` profile. The profile's assumed role and permissions are prerequisites, not resources recreated by this configuration.

```bash
cd main-account
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform validate
terraform plan
```

DNS record management is disabled by default. To manage a record, edit `terraform.tfvars`, set `manage_dns_record = true`, and supply the record name and IP address(es). Review the plan carefully before `terraform apply`.

## Project 2: Builder account — VPC, EKS and ECR

```bash
cd ../builder-account
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` before planning. At minimum, replace the example public API CIDR with your own public IP `/32`.

```bash
terraform init
terraform validate
terraform plan
```

Only after reviewing the plan and accepting the cost/security implications:

```bash
terraform apply
```

After creation, configure kubectl:

```bash
aws eks update-kubeconfig \
  --region eu-north-1 \
  --name psdit-k8s-banking-eks \
  --profile default

kubectl get nodes
```

The EKS project creates the cluster, managed node group, VPC networking, IAM roles and ECR repository. Terraform also installs the AWS Load Balancer Controller (its IRSA role, policy, and Helm release) so LoadBalancer Services get an NLB. Rancher, ExternalDNS, and application workloads are subsequent Kubernetes/Helm stages.

## Platform access: Rancher, Prometheus and Grafana

See [PLATFORM-ACCESS.md](PLATFORM-ACCESS.md) for the Route 53 records, NGINX Ingress
manifests, Helm install commands, TLS setup, and verification steps for Rancher,
Prometheus, and Grafana.

## State and locking

- Main state key: `route53-iam/terraform.tfstate`
- Builder state key: `eks-cluster/terraform.tfstate`
- Both backends use S3 native lockfiles (`use_lockfile = true`). No DynamoDB lock table is required.
- Keep Terraform state private. Do not commit `terraform.tfvars`, state files, credentials, or `.terraform/` directories.
- Backend initialization uses the profile configured in each `backend.tf`. Provider authentication also uses the corresponding AWS CLI profile.

## Destroying resources

`terraform destroy` in `builder-account/` deletes the EKS/VPC/ECR resources and may incur deletion delays. It does not delete either state bucket or the Route 53 hosted zone. The optional DNS record can be removed by disabling it and applying, or by destroying the Main account project if it is the only managed object in that state. Always inspect the plan first.
