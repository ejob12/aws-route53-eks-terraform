data "aws_route53_zone" "existing" {
  zone_id      = var.hosted_zone_id
  private_zone = false
}

# The TerraformRootDnsRole already exists and is assumed by the root-dns CLI
# profile. This project intentionally does not recreate or modify that role.
# DNS record management is opt-in to prevent accidental changes to live DNS.
resource "aws_route53_record" "managed" {
  count   = var.manage_dns_record ? 1 : 0
  zone_id = data.aws_route53_zone.existing.zone_id
  name    = var.record_name
  type    = var.record_type
  ttl     = var.record_ttl
  records = var.record_values

  lifecycle {
    precondition {
      condition     = length(var.record_values) > 0
      error_message = "Set record_values to at least one value when manage_dns_record is true."
    }
  }
}
