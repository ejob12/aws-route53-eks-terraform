variable "aws_region" {
  description = "AWS region for the Route 53 provider. Route 53 is global, but the provider requires a region."
  type        = string
  default     = "eu-north-1"
}

variable "environment" {
  description = "Tag value applied to managed DNS records."
  type        = string
  default     = "shared"
}

variable "hosted_zone_id" {
  description = "Existing public Route 53 hosted zone ID in the Main account."
  type        = string
  default     = "Z05928312YPBSMAGGV2UW"
}

variable "domain_name" {
  description = "Existing domain name associated with the hosted zone."
  type        = string
  default     = "psditconsulting.online"
}

variable "manage_dns_record" {
  description = "Set true only when you want Terraform to create/manage the example A record."
  type        = bool
  default     = false
}

variable "record_name" {
  description = "DNS record name. Use a relative name such as jenkins or a fully qualified name."
  type        = string
  default     = "jenkins"
}

variable "record_type" {
  description = "DNS record type for the optional example record."
  type        = string
  default     = "A"
  validation {
    condition     = contains(["A", "AAAA", "CNAME", "TXT"], var.record_type)
    error_message = "record_type must be one of A, AAAA, CNAME, or TXT."
  }
}

variable "record_values" {
  description = "Values for the optional DNS record. For an A record, provide IPv4 addresses."
  type        = list(string)
  default     = []
}

variable "record_ttl" {
  description = "TTL in seconds for the optional non-alias DNS record."
  type        = number
  default     = 300
}
