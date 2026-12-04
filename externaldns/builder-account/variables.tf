variable "aws_region" {
  description = "AWS region for the Builder provider and ExternalDNS AWS_REGION environment variables."
  type        = string
  default     = "eu-north-1"
}

variable "aws_profile" {
  description = "AWS CLI profile for the Builder account."
  type        = string
  default     = "default"
}

variable "environment" {
  description = "Environment tag value applied to IAM resources."
  type        = string
  default     = "dev"
}

variable "builder_account_id" {
  description = "Builder AWS account ID that owns the EKS cluster and IRSA role."
  type        = string
  default     = "298521811218"

  validation {
    condition     = length(var.builder_account_id) == 12 && can(regex("^[0-9]+$", var.builder_account_id))
    error_message = "builder_account_id must be a 12-digit AWS account ID."
  }
}

variable "root_account_id" {
  description = "Root AWS account ID that owns the Route 53 role."
  type        = string
  default     = "101257774115"

  validation {
    condition     = length(var.root_account_id) == 12 && can(regex("^[0-9]+$", var.root_account_id))
    error_message = "root_account_id must be a 12-digit AWS account ID."
  }
}

variable "cluster_name" {
  description = "Existing EKS cluster name in the Builder account. Override in terraform.tfvars if your cluster is named psdit-k8s-banking-eks."
  type        = string
  default     = "liontech-finance-eks"
}

variable "namespace" {
  description = "Kubernetes namespace for ExternalDNS."
  type        = string
  default     = "external-dns"
}

variable "service_account_name" {
  description = "Kubernetes service account annotated with the Builder IRSA role."
  type        = string
  default     = "external-dns"
}

variable "builder_role_name" {
  description = "Name of the IRSA role created in the Builder account."
  type        = string
  default     = "external-dns-irsa-role"
}

variable "assume_policy_name" {
  description = "Name of the Builder policy that permits sts:AssumeRole on the Root DNS role."
  type        = string
  default     = "ExternalDNSAssumeRootRolePolicy"
}

variable "root_role_name" {
  description = "Name of the cross-account Route 53 role in the Root account."
  type        = string
  default     = "ExternalDNSRoute53Role"
}

variable "external_id" {
  description = "Cross-account STS External ID. Generate once and use the same value in the root Terraform root."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.external_id) >= 16
    error_message = "external_id must be at least 16 characters. Generate it with: openssl rand -hex 24"
  }
}

variable "hosted_zone_id" {
  description = "Public Route 53 hosted zone ID to filter in ExternalDNS."
  type        = string
  default     = "Z05928312YPBSMAGGV2UW"
}

variable "domain_name" {
  description = "Domain filter passed to ExternalDNS."
  type        = string
  default     = "psditconsulting.online"
}

variable "txt_owner_id" {
  description = "TXT registry owner ID for this ExternalDNS installation."
  type        = string
  default     = "liontech-finance-eks-psditconsulting-online"
}

variable "sync_policy" {
  description = "ExternalDNS synchronization policy. upsert-only avoids automatic deletion."
  type        = string
  default     = "upsert-only"

  validation {
    condition     = contains(["create-only", "sync", "upsert-only"], var.sync_policy)
    error_message = "sync_policy must be create-only, sync, or upsert-only."
  }
}

variable "interval" {
  description = "ExternalDNS reconciliation interval."
  type        = string
  default     = "1m"
}

variable "release_name" {
  description = "Helm release name."
  type        = string
  default     = "external-dns"
}

variable "chart_version" {
  description = "ExternalDNS Helm chart version. Pinned for repeatable installs."
  type        = string
  default     = "1.23.0"
}

variable "create_test_resources" {
  description = "Create the optional NGINX test Deployment, Service and Ingress used to verify DNS automation."
  type        = bool
  default     = false
}

variable "test_namespace" {
  description = "Namespace for the optional test application."
  type        = string
  default     = "externaldns-test"
}

variable "test_hostname" {
  description = "Hostname for the optional test Ingress."
  type        = string
  default     = "test.psditconsulting.online"
}

variable "ingress_class_name" {
  description = "Ingress class used by the optional test Ingress."
  type        = string
  default     = "nginx"
}

variable "test_target" {
  description = "Optional external-dns.kubernetes.io/target value. Leave empty to use the Ingress status address."
  type        = string
  default     = ""
}
