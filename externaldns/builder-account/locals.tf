locals {
  oidc_issuer       = data.aws_eks_cluster.this.identity[0].oidc[0].issuer
  oidc_host         = replace(local.oidc_issuer, "https://", "")
  oidc_provider_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/${local.oidc_host}"

  builder_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.builder_role_name}"
  root_role_arn    = "arn:aws:iam::${var.root_account_id}:role/${var.root_role_name}"

  helm_values = {
    provider = {
      name = "aws"
    }

    sources = ["ingress"]

    domainFilters = [var.domain_name]

    policy       = var.sync_policy
    registry     = "txt"
    txtOwnerId   = var.txt_owner_id
    interval     = var.interval
    replicaCount = 1

    serviceAccount = {
      create = false
      name   = var.service_account_name
    }

    extraArgs = [
      "--aws-assume-role=${local.root_role_arn}",
      "--aws-assume-role-external-id=${var.external_id}",
      "--aws-zone-type=public",
      "--zone-id-filter=/hostedzone/${var.hosted_zone_id}",
    ]

    env = [
      {
        name  = "AWS_REGION"
        value = var.aws_region
      },
      {
        name  = "AWS_DEFAULT_REGION"
        value = var.aws_region
      },
    ]
  }
}
