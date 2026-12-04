variable "aws_region" {
  description = "Region used by the AWS provider. Route 53 is global, but the provider requires a region."
  type        = string
  default     = "eu-north-1"
}

variable "aws_profile" {
  description = "AWS CLI profile used by the provider. Change this only if root-dns cannot manage IAM. The S3 backend still uses root-dns."
  type        = string
  default     = "root-dns"
}

variable "environment" {
  description = "Environment tag value applied to IAM resources."
  type        = string
  default     = "shared"
}

variable "root_account_id" {
  description = "Root DNS AWS account ID that owns the hosted zone and ExternalDNSRoute53Role."
  type        = string
  default     = "101257774115"

  validation {
    condition     = length(var.root_account_id) == 12 && can(regex("^[0-9]+$", var.root_account_id))
    error_message = "root_account_id must be a 12-digit AWS account ID."
  }
}

variable "builder_account_id" {
  description = "Builder AWS account ID that owns the EKS cluster and external-dns-irsa-role."
  type        = string
  default     = "298521811218"

  validation {
    condition     = length(var.builder_account_id) == 12 && can(regex("^[0-9]+$", var.builder_account_id))
    error_message = "builder_account_id must be a 12-digit AWS account ID."
  }
}

variable "builder_role_name" {
  description = "Name of the Builder IAM role assumed by the ExternalDNS Kubernetes service account."
  type        = string
  default     = "external-dns-irsa-role"
}

variable "root_role_name" {
  description = "Name of the cross-account Route 53 role created in the Root account."
  type        = string
  default     = "ExternalDNSRoute53Role"
}

variable "root_policy_name" {
  description = "Name of the scoped Route 53 policy created in the Root account."
  type        = string
  default     = "ExternalDNSRoute53Policy"
}

variable "hosted_zone_id" {
  description = "Public Route 53 hosted zone ID that ExternalDNS is allowed to modify."
  type        = string
  default     = "Z05928312YPBSMAGGV2UW"
}

variable "domain_name" {
  description = "DNS domain associated with the hosted zone."
  type        = string
  default     = "psditconsulting.online"
}

variable "external_id" {
  description = "Cross-account STS External ID. Generate once and use the same value in the root and builder Terraform roots."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.external_id) >= 16
    error_message = "external_id must be at least 16 characters. Generate it with: openssl rand -hex 24"
  }
}
