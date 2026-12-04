# ExternalDNS — EKS Builder account to Route 53 Root account

This folder adds **two new independent Terraform root modules** for Exercise 9. It does not modify the existing `main-account/` or `builder-account/` projects.

```text
externaldns/
├── root-account/     # Root 101257774115: ExternalDNSRoute53Policy + ExternalDNSRoute53Role
└── builder-account/  # Builder 298521811218: IRSA role, service account, namespace, Helm release
```

## Architecture

1. The ExternalDNS pod runs in the Builder EKS cluster with Kubernetes service account `external-dns:external-dns`.
2. IRSA maps that service account to Builder IAM role `external-dns-irsa-role`.
3. The Builder role has exactly one permission: `sts:AssumeRole` on `arn:aws:iam::101257774115:role/ExternalDNSRoute53Role`.
4. The Root role trusts only that Builder role and requires the same `sts:ExternalId` used by the Helm release.
5. The Root role may change records only in hosted zone `Z05928312YPBSMAGGV2UW` (`psditconsulting.online`).
6. ExternalDNS watches Ingress resources and creates/updates DNS records through the assumed Root role.

The two role ARNs are constructed from account IDs and role names, so there is **no circular Terraform state dependency**. Apply Root first, then Builder.

## State

| Root module | AWS account | Profile | S3 state key |
|---|---:|---|---|
| `externaldns/root-account/` | `101257774115` | `root-dns` | `externaldns-root/terraform.tfstate` |
| `externaldns/builder-account/` | `298521811218` | `default` | `externaldns-builder/terraform.tfstate` |

The S3 backend profiles are fixed in `versions.tf`, matching the rest of this repository. The provider profile is configurable with `aws_profile` if you need a separate IAM administration profile in Root.

## Prerequisites

- Terraform `>= 1.10.0`, AWS CLI, `kubectl`, and Helm 3.
- Profiles `root-dns` and `default` already configured.
- An **ACTIVE** EKS cluster in Builder with nodes Ready.
- The cluster's IAM OIDC provider already associated. The existing `builder-account/` Terraform root already defines `aws_iam_openid_connect_provider.eks`; this ExternalDNS root only reads it and will not create a duplicate.
- An NGINX Ingress controller with a load balancer address before you enable the optional test Ingress.
- The `root-dns` identity must be allowed to manage IAM roles/policies. It currently lacks IAM read permissions, so either grant the required IAM actions to `TerraformRootDnsRole` or set `aws_profile` in `root-account/terraform.tfvars` to a profile that has them.
- The Builder identity must be allowed to create IAM roles/policies, attach policies, describe EKS, read the OIDC provider, and authenticate to the EKS cluster.

At the time these files were generated, these prerequisites were **not yet met**:

- `aws eks list-clusters --profile default --region eu-north-1` returned no clusters. Neither `liontech-finance-eks` nor `psdit-k8s-banking-eks` was found.
- No IAM OIDC providers were listed in the Builder account.
- `root-dns` could read the hosted zone but returned `AccessDenied` for `iam:GetRole`, `iam:ListPolicies`, `iam:GetPolicy`, and `iam:ListAttachedRolePolicies`.

Resolve those before running `terraform apply`.

## 1. Generate one External ID

Run this once and use the same value in both `terraform.tfvars` files:

```bash
openssl rand -hex 24
```

Do not regenerate it between the Root and Builder applies. Treat it as a secret: it is stored in Terraform state and appears in the ExternalDNS pod arguments as `--aws-assume-role-external-id`.

## 2. Configure the Root module

```bash
cd externaldns/root-account
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars and set external_id

terraform fmt -check
terraform init
terraform validate
terraform plan
```

Review the plan, then:

```bash
terraform apply
```

Expected resources:

- `aws_iam_policy.externaldns_route53`
- `aws_iam_role.externaldns_route53`
- `aws_iam_role_policy_attachment.externaldns_route53`

Copy the output `root_role_arn` if you need it for verification. It should be:

```text
arn:aws:iam::101257774115:role/ExternalDNSRoute53Role
```

If a CLI-created `ExternalDNSRoute53Policy` or `ExternalDNSRoute53Role` already exists, do not apply Terraform definitions alongside it. Either import those resources into this state or remove them before applying.

## 3. Configure the Builder module

```bash
cd ../builder-account
cp terraform.tfvars.example terraform.tfvars
# Set the SAME external_id and the real cluster_name
```

Important: if your actual cluster is `psdit-k8s-banking-eks`, change `cluster_name` accordingly. The example uses `liontech-finance-eks` from the exercise text.

```bash
terraform fmt -check
terraform init
terraform validate
terraform plan
```

Review the plan, then:

```bash
terraform apply
```

Expected resources:

- `aws_iam_role.externaldns_irsa`
- `aws_iam_policy.assume_root_role`
- `aws_iam_role_policy_attachment.assume_root_role`
- `kubernetes_namespace.external_dns`
- `kubernetes_service_account.external_dns`
- `helm_release.external_dns`

Optional test resources are created only when `create_test_resources = true`:

- `kubernetes_namespace.test`
- `kubernetes_deployment.test`
- `kubernetes_service.test`
- `kubernetes_ingress_v1.test`

## 4. Verify

```bash
kubectl get namespace external-dns
kubectl get serviceaccount external-dns -n external-dns -o yaml
kubectl get deployment external-dns -n external-dns
kubectl get pods -n external-dns
kubectl logs deployment/external-dns -n external-dns --tail=100
helm get values external-dns -n external-dns
```

In the logs, confirm there are no `WebIdentityErr`, `AccessDenied`, `AssumeRole`, or `failed to list hosted zones` errors.

To create the test DNS record, first confirm the Ingress controller has a load balancer address, then set `create_test_resources = true` in `builder-account/terraform.tfvars` and apply again. If the Ingress status does not publish an address, set `test_target` to the load balancer hostname.

Verify the record from the Root account:

```bash
aws route53 list-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --profile root-dns \
  --query "ResourceRecordSets[?contains(Name, 'test.psditconsulting.online')]" \
  --output table
```

You should see both the A/CNAME record and its ExternalDNS TXT ownership record.

## Cleanup

Destroy in reverse order:

```bash
cd externaldns/builder-account && terraform destroy
cd ../root-account && terraform destroy
```

Because `sync_policy` is `upsert-only`, destroying the Helm release does not automatically delete DNS records already created in Route 53.
