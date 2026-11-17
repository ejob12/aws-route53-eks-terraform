output "aws_account_id" {
  description = "AWS account used by the root-dns profile."
  value       = data.aws_caller_identity.current.account_id
}

output "hosted_zone_id" {
  description = "Existing Route 53 hosted zone ID."
  value       = data.aws_route53_zone.existing.zone_id
}

output "hosted_zone_name" {
  description = "DNS name of the existing hosted zone."
  value       = data.aws_route53_zone.existing.name
}

output "nameservers" {
  description = "Authoritative name servers for the hosted zone."
  value       = data.aws_route53_zone.existing.name_servers
}

output "managed_record_fqdn" {
  description = "FQDN of the optional record managed by this project; null when disabled."
  value       = var.manage_dns_record ? aws_route53_record.managed[0].fqdn : null
}
