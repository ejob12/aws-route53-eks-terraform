provider "aws" {
  region  = var.aws_region
  profile = "root-dns"

  default_tags {
    tags = {
      Project     = "psdit-k8s-banking"
      Environment = var.environment
      ManagedBy   = "Terraform"
      Account     = "main-dns"
    }
  }
}

data "aws_caller_identity" "current" {}
