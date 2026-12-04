terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }

    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.30.0, < 3.0.0"
    }

    helm = {
      source  = "hashicorp/helm"
      version = ">= 2.17.0, < 3.0.0"
    }
  }

  backend "s3" {
    bucket       = "psdit-k8s-banking-tfstate-298521811218-eu-north-1"
    key          = "externaldns-builder/terraform.tfstate"
    region       = "eu-north-1"
    profile      = "default"
    encrypt      = true
    use_lockfile = true
  }
}
