output "builder_role_arn" {
  description = "IRSA role ARN used by the ExternalDNS service account."
  value       = aws_iam_role.externaldns_irsa.arn
}

output "oidc_provider_arn" {
  description = "Existing EKS OIDC provider used by the IRSA trust policy."
  value       = data.aws_iam_openid_connect_provider.eks.arn
}

output "root_role_arn" {
  description = "Root Route 53 role assumed by ExternalDNS."
  value       = local.root_role_arn
}

output "external_dns_namespace" {
  description = "Namespace where ExternalDNS is installed."
  value       = kubernetes_namespace.external_dns.metadata[0].name
}

output "external_dns_service_account" {
  description = "Service account annotated with the IRSA role ARN."
  value       = kubernetes_service_account.external_dns.metadata[0].name
}

output "helm_release_name" {
  description = "Installed ExternalDNS Helm release."
  value       = helm_release.external_dns.name
}

output "test_hostname" {
  description = "Optional test hostname managed when create_test_resources is true."
  value       = var.create_test_resources ? var.test_hostname : null
}
