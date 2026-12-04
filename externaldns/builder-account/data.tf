# This OIDC provider is normally created by the main builder-account Terraform
# root. This configuration only reads it; it never creates a duplicate.
data "aws_iam_openid_connect_provider" "eks" {
  arn = local.oidc_provider_arn
}
