# Main (Root DNS) AWS account — Route 53

Account: `101257774115`  
CLI profile: `root-dns` (assumes `TerraformRootDnsRole`)  
Region used by the provider: `eu-north-1` (Route 53 is global)  
Hosted zone: `psditconsulting.online` (`Z05928312YPBSMAGGV2UW`)

This root module looks up the existing public hosted zone and, optionally, manages one DNS
record. It does **not** create or modify `TerraformRootDnsRole`; that role and the
`root-dns` profile are prerequisites created in the master
[Phase 0](../README.md#5-phase-0--aws-cli-profiles-and-cross-account-iam).

The EKS cluster, ingress NLB and workloads live in the Builder account
(`298521811218`). This account only owns DNS.

---

## Prerequisites

1. `root-dns` works and resolves to the Main account:

   ```bash
   aws sts get-caller-identity --profile root-dns
   # Account must be 101257774115
   ```

2. `TerraformRootDnsRole` has:
   - `Route53HostedZoneManagementPolicy` (hosted-zone record management), and
   - `TerraformStateBucketPolicy` (state bucket access).

3. The state bucket exists:

   ```bash
   aws s3api head-bucket \
     --bucket psdit-k8s-banking-tfstate-101257774115-eu-north-1 \
     --profile root-dns
   ```

4. Terraform `>= 1.10.0`.

---

## Initialize and validate

```bash
cd main-account
cp terraform.tfvars.example terraform.tfvars

aws sts get-caller-identity --profile root-dns
terraform version
terraform init
terraform fmt -recursive
terraform validate
terraform plan
```

The initial plan must only **read** the existing hosted zone. Because
`manage_dns_record = false` by default, no record is created.

```bash
terraform apply
```

Outputs include `hosted_zone_id`, `hosted_zone_name`, and `nameservers`.

---

## Optional Terraform-managed record

The project defaults to not owning any live DNS record, to avoid accidental changes. To let
Terraform manage one record, edit `terraform.tfvars`:

```hcl
manage_dns_record = true
record_name       = "jenkins"          # relative name or FQDN
record_type       = "A"                # A, AAAA, CNAME, or TXT
record_values     = ["203.0.113.10"]   # IPv4 for A; adjust per type
record_ttl        = 300
```

```bash
terraform plan     # inspect the proposed record
terraform apply
```

To stop managing it, set `manage_dns_record = false` and apply again (or remove it in a
`DELETE` change batch if it was created outside Terraform). Do not let Terraform and
ExternalDNS manage the same record at the same time.

---

## Manual DNS records (recommended for the hands-on flow)

Most records in this project are created with explicit Route 53 change batches or by
ExternalDNS. The repository contains ready-made `*-dns.json` files:

| File | Hostname |
|---|---|
| `app-dns.json` | `app.psditconsulting.online` |
| `rancher-dns.json` | `rancher.psditconsulting.online` |
| `prometheus-dns.json` | `prometheus.psditconsulting.online` |
| `grafana-dns.json` | `grafana.psditconsulting.online` |

Each is a `CNAME` to the ingress NLB. The checked-in value is an example; replace it with the
**current** NLB hostname from the Builder account:

```bash
# From the Builder profile
LB_DNS="$(kubectl get service ingress-nginx-controller -n ingress-nginx \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
printf '%s\n' "$LB_DNS"
```

Update the `Value` field in the relevant JSON file, then apply it:

```bash
aws route53 change-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --change-batch file://app-dns.json \
  --profile root-dns
```

Or generate the file directly:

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

`UPSERT` is idempotent, so the command is safe to rerun. The command prints a change ID;
confirm it reached `INSYNC`:

```bash
aws route53 get-change --id /change/CHANGE_ID --profile root-dns
```

List records to confirm:

```bash
aws route53 list-resource-record-sets \
  --hosted-zone-id Z05928312YPBSMAGGV2UW \
  --profile root-dns \
  --query "ResourceRecordSets[?contains(Name, 'psditconsulting.online')]" \
  --output table
```

### CNAME vs Alias

- Use a `CNAME` for a subdomain that points at a load-balancer DNS name. This is the simplest
  cross-account option.
- Do not point a `CNAME` at a bare/apex domain such as `psditconsulting.online`; use an
  Alias `A` record there.
- Never hard-code load-balancer IP addresses. NLB/ELB addresses can change.

---

## Deleting a manual record

Change `"Action": "UPSERT"` to `"Action": "DELETE"` in the JSON (keep the exact name, type,
TTL and value) and rerun the `change-resource-record-sets` command. Do not delete the zone's
`NS` or `SOA` records.

---

## Notes

- The four name servers (`ns-365.awsdns-45.com`, `ns-1586.awsdns-06.co.uk`,
  `ns-1105.awsdns-10.org`, `ns-671.awsdns-19.net`) must stay unchanged.
- DNS propagation after an `INSYNC` change is usually fast, but resolvers may cache negative
  answers. Test with `dig +short <host> @1.1.1.1`.
- If ExternalDNS (Phase 9) later manages these hostnames, remove the manual records first to
  avoid fighting over the same name.
