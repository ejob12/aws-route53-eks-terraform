terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    bucket       = "psdit-k8s-banking-tfstate-298521811218-eu-north-1"
    key          = "eks-cluster/terraform.tfstate"
    region       = "eu-north-1"
    profile      = "default"
    encrypt      = true
    use_lockfile = true
  }
}
