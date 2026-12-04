output "root_role_arn" {
  description = "ARN of the Root ExternalDNSRoute53Role assumed by ExternalDNS."
  value       = aws_iam_role.externaldns_route53.arn
}

output "root_policy_arn" {
  description = "ARN of the scoped Route 53 policy attached to the Root role."
  value       = aws_iam_policy.externaldns_route53.arn
}

output "builder_role_arn_trusted" {
  description = "Builder IAM role ARN allowed to assume the Root role."
  value       = local.builder_role_arn
}

output "hosted_zone_id" {
  description = "Hosted zone that ExternalDNS is permitted to modify."
  value       = data.aws_route53_zone.this.zone_id
}
