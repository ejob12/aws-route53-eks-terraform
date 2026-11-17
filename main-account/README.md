# Main AWS account — Route 53

Account: `101257774115`  
CLI profile: `root-dns`  
Region: `eu-north-1`  
Hosted zone: `psditconsulting.online` (`Z05928312YPBSMAGGV2UW`)

This root module looks up the existing hosted zone and optionally manages one DNS record. It does not create the existing `TerraformRootDnsRole`; the `root-dns` profile already assumes that role.

## Initialize and validate

```bash
aws sts get-caller-identity --profile root-dns
terraform version
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform fmt -recursive
terraform validate
terraform plan
```

The initial plan should only read the existing hosted zone and show no DNS record creation because `manage_dns_record` defaults to `false`.

## Optional DNS record

Edit `terraform.tfvars`, set `manage_dns_record = true`, and set `record_values` to the correct target. For an A record, values must be IPv4 addresses. Then run `terraform plan` and inspect the proposed record before `terraform apply`.
