variable "github_owner" {
  description = "GitHub account that will own the repository."
  type        = string
  default     = "ejob12"
}

variable "repository_name" {
  description = "Name of the repository to create."
  type        = string
  default     = "aws-route-53-eks-terraform"
}

variable "repository_description" {
  description = "Description for the new GitHub repository."
  type        = string
  default     = "Terraform configurations for AWS Route 53 and EKS."
}

variable "repository_visibility" {
  description = "Visibility for the new repository."
  type        = string
  default     = "private"

  validation {
    condition     = contains(["private", "public"], var.repository_visibility)
    error_message = "repository_visibility must be private or public."
  }
}
