# GitHub repository

This Terraform root module creates `ejob12/aws-route-53-eks-terraform` as a
private repository by default. It leaves the repository empty so the local
workspace can provide its initial commit.

Set `GITHUB_TOKEN` in your shell to a GitHub token authorized to create
repositories for the account, then review and apply:

```bash
export GITHUB_TOKEN=...
terraform init
terraform plan
terraform apply
```

Do not put the token in a `.tfvars` file or commit it. The Terraform state
records repository metadata; keep the state private and do not commit it.

Set `repository_visibility = "public"` only if the workspace contents have
been reviewed and are safe to publish. The root workspace ignores Terraform
state, `.terraform/`, and actual `.tfvars` files.
