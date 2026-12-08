# ExternalDNS — Builder EKS to Root Route 53 (cross-account)

This folder contains two independent Terraform root modules that automate DNS. It does not
modify `main-account/` or `builder-account/`.

```text
externaldns/
├── root-account/     # Main 101257774115: ExternalDNSRoute53Policy + ExternalDNSRoute53Role
└── builder-account/  # Builder 298521811218: IRSA role, service account, namespace, Helm release
```

The manual DNS flow in the master [Phase 5](../README.md#10-phase-5--manual-dns-records-and-the-demo-application)
should work before you enable automation.

---

## Architecture

1. ExternalDNS runs in the Builder EKS cluster as service account `external-dns:external-dns`.
2. **IRSA** maps that service account to the Builder IAM role `external-dns-irsa-role`.
3. The Builder role has exactly one permission: `sts:AssumeRole` on
   `arn:aws:iam::101257774115:role/ExternalDNSRoute53Role`.
4. The Root role trusts only that Builder role and requires the shared `sts:ExternalId`.
5. The Root role can change records only in `Z05928312YPBSMAGGV2UW`
   (`psditconsulting.online`).
6. ExternalDNS watches Ingress resources and creates/updates records through the assumed
   Root role.

The two role ARNs are constructed from account IDs and role names, so there is no circular
Terraform state dependency. **Apply Root first, then Builder.**

> This module uses IRSA (the cluster OIDC provider). EKS Pod Identity is an alternative for
> new workloads, but this code is written for IRSA. Do not mix the two for the same service
> account.

---

## State and profiles

| Root module | AWS account | Profile | S3 state key |
|---|---:|---|---|
| `externaldns/root-account/` | `101257774115` | `root-dns` | `externaldns-root/terraform.tfstate` |
| `externaldns/builder-account/` | `298521811218` | `default` | `externaldns-builder/terraform.tfstate` |

The S3 backends are fixed in each `versions.tf`. The provider profile for the Root module is
configurable with `aws_profile`.

---

## Prerequisites

- Terraform `>= 1.10.0`, AWS CLI, `kubectl`, Helm 3.
- Profiles `root-dns` and `default` configured and verified.
- An **ACTIVE** EKS cluster in the Builder account with nodes Ready.
- The cluster OIDC provider already associated. `builder-account/` already creates
  `aws_iam_openid_connect_provider.eks`; this module only reads it.
- NGINX (or Traefik) Ingress installed with a load-balancer address before enabling the
  optional test Ingress.
- Both state buckets already exist (master Phase 1).

### Root IAM permission

`terraform apply` in `root-account/` creates IAM resources, so the identity that runs it must
be allowed to create roles and policies. `TerraformRootDnsRole` does **not** have IAM
permissions by default. Choose one:

**Option A (recommended) — extend `TerraformRootDnsRole`.** Attach this inline policy
(`ExternalDNSRootTerraformIamPolicy`) in the Main account:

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

**Option B — use a Root admin profile.** Set `aws_profile` in
`root-account/terraform.tfvars` to a profile authenticated to a Root IAM identity that can
manage IAM. The S3 backend still uses `root-dns`.

---

## 1. Generate one External ID

Run once and reuse the exact value in both `terraform.tfvars` files:

```bash
openssl rand -hex 24
```

Treat it as a secret: it is stored in Terraform state and passed to the ExternalDNS pod as
`--aws-assume-role-external-id`. Do not regenerate between the Root and Builder applies.

---

## 2. Apply the Root module

```bash
cd externaldns/root-account
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars:
#   external_id = "<the generated value>"
#   aws_profile = "root-dns"   (or a Root admin profile)

terraform fmt -check
terraform init
terraform validate
terraform plan
terraform apply
```

Expected resources:

- `aws_iam_policy.externaldns_route53` (`ExternalDNSRoute53Policy`)
- `aws_iam_role.externaldns_route53` (`ExternalDNSRoute53Role`)
- `aws_iam_role_policy_attachment.externaldns_route53`

The output `root_role_arn` must be:

```text
arn:aws:iam::101257774115:role/ExternalDNSRoute53Role
```

The trust policy on that role allows only
`arn:aws:iam::298521811218:role/external-dns-irsa-role` with the External ID.

---

## 3. Apply the Builder module

```bash
cd ../builder-account
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars:
#   external_id  = "<the SAME value as Root>"
#   cluster_name defaults to "psdit-k8s-banking-eks"; change it only if yours differs

terraform fmt -check
terraform init
terraform validate
terraform plan
terraform apply
```

Expected resources:

- `aws_iam_role.externaldns_irsa` (`external-dns-irsa-role`)
- `aws_iam_policy.assume_root_role`
- `aws_iam_role_policy_attachment.assume_root_role`
- `kubernetes_namespace.external_dns`
- `kubernetes_service_account.external_dns`
- `helm_release.external_dns`

Optional test resources when `create_test_resources = true`:

- `kubernetes_namespace.test`
- `kubernetes_deployment.test`
- `kubernetes_service.test`
- `kubernetes_ingress_v1.test`

The Helm release passes:

```text
--aws-assume-role=arn:aws:iam::101257774115:role/ExternalDNSRoute53Role
--aws-assume-role-external-id=<external_id>
--aws-zone-type=public
--zone-id-filter=/hostedzone/Z05928312YPBSMAGGV2UW
```

with `sources = ["ingress"]`, `policy = "upsert-only"`, `registry = "txt"`, and
`domainFilters = ["psditconsulting.online"]`.

---

## 4. Verify

```bash
kubectl get namespace external-dns
kubectl get serviceaccount external-dns -n external-dns -o yaml
kubectl get deployment external-dns -n external-dns
kubectl get pods -n external-dns
kubectl logs deployment/external-dns -n external-dns --tail=100
helm get values external-dns -n external-dns
```

In the logs, confirm there are no `WebIdentityErr`, `AccessDenied`, `AssumeRole`, or
`failed to list hosted zones` errors.

### Test record

1. Confirm the Ingress controller has an NLB address.
2. Set `create_test_resources = true` in `builder-account/terraform.tfvars`.
3. Apply again.
4. If the Ingress status does not publish an address, set `test_target` to the NLB hostname.

Verify from the Root account:

```bash
aws route53 list-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --profile root-dns \
  --query "ResourceRecordSets[?contains(Name, 'test.psditconsulting.online')]" \
  --output table
```

You should see the record plus its ExternalDNS TXT ownership record.

---

## 5. Hand over manually created records

ExternalDNS normally creates an `A`/alias record for an Ingress-backed NLB. A `CNAME` and an
`A` record cannot coexist at the same name. In a maintenance window:

1. Confirm ExternalDNS runs with the correct permissions.
2. Confirm the Ingress is visible to ExternalDNS.
3. Delete the manual `CNAME` record (change `UPSERT` to `DELETE` in the JSON, or delete it in
   the console).
4. Let ExternalDNS create the alias/A record.
5. Verify the TXT ownership record and the new record.

`policy = "upsert-only"` means ExternalDNS creates and updates records but does not delete
them when Kubernetes resources disappear. Do not run manual `UPSERT` and ExternalDNS against
the same hostname at the same time.

---

## 6. Cleanup

Destroy in reverse order:

```bash
cd externaldns/builder-account && terraform destroy
cd ../root-account && terraform destroy
```

Because the policy is `upsert-only`, destroying the Helm release does **not** delete DNS
records already created in Route 53. Delete those records explicitly if required.

---

## Troubleshooting

| Symptom | Check |
|---|---|
| `AccessDenied` creating IAM in Root | Attach `ExternalDNSRootTerraformIamPolicy` or use a Root admin `aws_profile` |
| `WebIdentityErr` | OIDC provider exists, service-account annotation, `:sub`/`:aud` conditions |
| `AssumeRole` AccessDenied | Root trust policy Builder role ARN and matching External ID |
| `failed to list hosted zones` | Root policy `ListHostedZones`/`ListHostedZonesByName` |
| No records created | Ingress class/status, `sources`, `domainFilters`, `zone-id-filter` |
| `AccessDenied` on Route 53 actions | Confirm the Terraform policy includes `GetHostedZone`, `GetChange`, `ListHostedZones`, `ListResourceRecordSets`, `ChangeResourceRecordSets` |
| Record exists but does not resolve | Route 53 change not `INSYNC`, TXT ownership, negative DNS caching |
