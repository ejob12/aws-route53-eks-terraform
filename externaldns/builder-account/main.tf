data "aws_iam_policy_document" "externaldns_irsa_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.eks.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["system:serviceaccount:${var.namespace}:${var.service_account_name}"]
    }
  }
}

resource "aws_iam_role" "externaldns_irsa" {
  name               = var.builder_role_name
  description        = "IRSA role for ExternalDNS running in ${var.cluster_name}"
  assume_role_policy = data.aws_iam_policy_document.externaldns_irsa_trust.json
}

data "aws_iam_policy_document" "assume_root_role" {
  statement {
    effect    = "Allow"
    actions   = ["sts:AssumeRole"]
    resources = [local.root_role_arn]
  }
}

resource "aws_iam_policy" "assume_root_role" {
  name        = var.assume_policy_name
  description = "Allow the ExternalDNS IRSA role to assume the Root Route 53 role"
  policy      = data.aws_iam_policy_document.assume_root_role.json
}

resource "aws_iam_role_policy_attachment" "assume_root_role" {
  role       = aws_iam_role.externaldns_irsa.name
  policy_arn = aws_iam_policy.assume_root_role.arn
}

resource "kubernetes_namespace" "external_dns" {
  metadata {
    name = var.namespace
  }
}

resource "kubernetes_service_account" "external_dns" {
  metadata {
    name      = var.service_account_name
    namespace = kubernetes_namespace.external_dns.metadata[0].name

    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.externaldns_irsa.arn
    }
  }

  automount_service_account_token = true
}

resource "helm_release" "external_dns" {
  name             = var.release_name
  namespace        = kubernetes_namespace.external_dns.metadata[0].name
  repository       = "https://kubernetes-sigs.github.io/external-dns/"
  chart            = "external-dns"
  version          = var.chart_version
  create_namespace = false
  wait             = true
  atomic           = true
  timeout          = 300

  values = [yamlencode(local.helm_values)]

  depends_on = [kubernetes_service_account.external_dns]
}
