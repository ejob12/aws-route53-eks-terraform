locals {
  builder_role_arn = "arn:aws:iam::${var.builder_account_id}:role/${var.builder_role_name}"
  hosted_zone_arn  = "arn:aws:route53:::hostedzone/${var.hosted_zone_id}"
}

data "aws_iam_policy_document" "externaldns_route53" {
  statement {
    sid    = "ManageRecordsInHostedZone"
    effect = "Allow"
    actions = [
      "route53:ChangeResourceRecordSets",
      "route53:ListResourceRecordSets",
      "route53:GetHostedZone",
    ]
    resources = [local.hosted_zone_arn]
  }

  statement {
    sid       = "ReadRoute53Changes"
    effect    = "Allow"
    actions   = ["route53:GetChange"]
    resources = ["arn:aws:route53:::change/*"]
  }

  statement {
    sid       = "DiscoverHostedZone"
    effect    = "Allow"
    actions   = ["route53:ListHostedZones", "route53:ListHostedZonesByName"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "externaldns_route53" {
  name        = var.root_policy_name
  description = "Allow ExternalDNS to manage records only in the ${var.domain_name} hosted zone"
  policy      = data.aws_iam_policy_document.externaldns_route53.json
}

data "aws_iam_policy_document" "externaldns_root_trust" {
  statement {
    sid     = "AllowBuilderExternalDNSRole"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [local.builder_role_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.external_id]
    }
  }
}

resource "aws_iam_role" "externaldns_route53" {
  name               = var.root_role_name
  description        = "Cross-account Route 53 role for ExternalDNS running in the Builder EKS cluster"
  assume_role_policy = data.aws_iam_policy_document.externaldns_root_trust.json
}

resource "aws_iam_role_policy_attachment" "externaldns_route53" {
  role       = aws_iam_role.externaldns_route53.name
  policy_arn = aws_iam_policy.externaldns_route53.arn
}
