variable "aws_region" {
  description = "AWS region for all Builder account infrastructure."
  type        = string
  default     = "eu-north-1"
}

variable "project_name" {
  description = "Short project name used in resource names and tags."
  type        = string
  default     = "psdit-k8s-banking"
}

variable "environment" {
  description = "Environment tag."
  type        = string
  default     = "dev"
}

variable "vpc_cidr" {
  description = "CIDR block for the EKS VPC."
  type        = string
  default     = "10.40.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "Two public subnet CIDRs, one per Availability Zone."
  type        = list(string)
  default     = ["10.40.0.0/20", "10.40.16.0/20"]
  validation {
    condition     = length(var.public_subnet_cidrs) == 2
    error_message = "Provide exactly two public subnet CIDRs."
  }
}

variable "private_subnet_cidrs" {
  description = "Two private subnet CIDRs, one per Availability Zone."
  type        = list(string)
  default     = ["10.40.32.0/20", "10.40.48.0/20"]
  validation {
    condition     = length(var.private_subnet_cidrs) == 2
    error_message = "Provide exactly two private subnet CIDRs."
  }
}

variable "cluster_name" {
  description = "EKS cluster name."
  type        = string
  default     = "psdit-k8s-banking-eks"
}

variable "cluster_endpoint_public_access" {
  description = "Whether the Kubernetes API endpoint is publicly reachable."
  type        = bool
  default     = true
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "CIDR ranges allowed to reach the public Kubernetes API endpoint. Replace the example with your public IP/32."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "node_instance_types" {
  description = "EC2 instance types for the managed node group."
  type        = list(string)
  default     = ["m7i-flex.large"]
}

variable "node_desired_size" {
  description = "Desired number of EKS worker nodes."
  type        = number
  default     = 2
}

variable "node_min_size" {
  description = "Minimum number of EKS worker nodes."
  type        = number
  default     = 1
}

variable "node_max_size" {
  description = "Maximum number of EKS worker nodes."
  type        = number
  default     = 3
}

variable "enable_nat_gateway" {
  description = "Create one NAT Gateway for private subnet outbound internet access. NAT Gateways incur hourly and data processing charges."
  type        = bool
  default     = true
}

variable "ecr_repository_name" {
  description = "Name of the private ECR repository for the banking application."
  type        = string
  default     = "psdit-k8s-banking-app"
}

variable "aws_load_balancer_controller_chart_version" {
  description = "Version of the AWS Load Balancer Controller Helm chart to install."
  type        = string
  default     = "3.7.1"
}
