provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile

  default_tags {
    tags = {
      Project     = "psdit-k8s-banking"
      Environment = var.environment
      ManagedBy   = "Terraform"
      Account     = "root-dns"
      Component   = "external-dns"
    }
  }
}

data "aws_caller_identity" "current" {}

data "aws_route53_zone" "this" {
  zone_id      = var.hosted_zone_id
  private_zone = false
}

check "root_account_identity" {
  assert {
    condition     = data.aws_caller_identity.current.account_id == var.root_account_id
    error_message = "The ExternalDNS root provider must be authenticated to AWS account ${var.root_account_id}."
  }
}

check "hosted_zone_name" {
  assert {
    condition     = trimsuffix(data.aws_route53_zone.this.name, ".") == var.domain_name
    error_message = "Hosted zone ${var.hosted_zone_id} is not ${var.domain_name}. Check hosted_zone_id and domain_name."
  }
}
