provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile

  default_tags {
    tags = {
      Project     = "psdit-k8s-banking"
      Environment = var.environment
      ManagedBy   = "Terraform"
      Account     = "builder"
      Component   = "external-dns"
    }
  }
}

data "aws_caller_identity" "current" {}

data "aws_eks_cluster" "this" {
  name = var.cluster_name
}

data "aws_eks_cluster_auth" "this" {
  name = var.cluster_name
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.this.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.this.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.this.token
}

provider "helm" {
  kubernetes {
    host                   = data.aws_eks_cluster.this.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.this.certificate_authority[0].data)
    token                  = data.aws_eks_cluster_auth.this.token
  }
}

check "builder_account_identity" {
  assert {
    condition     = data.aws_caller_identity.current.account_id == var.builder_account_id
    error_message = "The ExternalDNS builder provider must be authenticated to AWS account ${var.builder_account_id}."
  }
}

check "eks_cluster_active" {
  assert {
    condition     = data.aws_eks_cluster.this.status == "ACTIVE"
    error_message = "EKS cluster ${var.cluster_name} must be ACTIVE before ExternalDNS is installed."
  }
}
