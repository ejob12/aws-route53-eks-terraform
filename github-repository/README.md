# GitHub repository (optional)

This Terraform root module is unrelated to the AWS accounts. It creates
`ejob12/aws-route53-eks-terraform` as a **private** repository by default and leaves it
empty so the local workspace can provide the initial commit.

Use it only if you want Terraform to create the remote repository. It is not required for the
Route 53/EKS deployment.

Set a GitHub token in your shell (do not put it in `.tfvars` or commit it):

```bash
export GITHUB_TOKEN=...
```

Then:

```bash
cd github-repository
terraform init
terraform plan
terraform apply
```

Outputs: `html_url` and `ssh_clone_url`.

Notes:

- The Terraform state records repository metadata. Keep it private; do not commit
  `terraform.tfstate*` or `.terraform/`.
- Set `repository_visibility = "public"` only after reviewing the workspace contents for
  secrets.
- The root `.gitignore` already excludes Terraform state, `.terraform/`, and real `.tfvars`
  files.
