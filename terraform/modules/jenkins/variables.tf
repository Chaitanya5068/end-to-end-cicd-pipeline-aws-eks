variable "name_prefix" {
  description = "AWS resource naming prefix"
  type        = string
  default     = "devops"
}

variable "vpc_id" {
  description = "VPC ID for Jenkins"
  type        = string
}

variable "subnet_id" {
  description = "Public subnet ID for Jenkins"
  type        = string
}

variable "instance_type" {
  description = "Jenkins EC2 instance type"
  type        = string
  default     = "t3.large"
}

variable "root_volume_size" {
  description = "Root EBS volume size in GB"
  type        = number
  default     = 50
}

variable "iam_instance_profile_name" {
  description = "Jenkins IAM instance profile"
  type        = string
}

variable "scripts_directory" {
  description = "Directory containing installation scripts"
  type        = string
}

variable "aws_region" {
  type        = string
  description = "AWS deployment region"
}

variable "eks_cluster_name" {
  type        = string
  description = "Target EKS cluster"
}

variable "ecr_repository_name" {
  type        = string
  description = "Target ECR repository"
}

variable "application_namespace" {
  type        = string
  description = "Target Kubernetes namespace"
}

variable "logs_bucket_name" {
  description = "Optional centralized log bucket"
  type        = string
  default     = ""
}

variable "ec2_log_group" {
  description = "Optional EC2 CloudWatch log group"
  type        = string
  default     = ""
}

variable "repository_branch" {
  description = "Reviewed literal Git branch for Jenkins"
  type        = string
  default     = "main"

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9._/-]{0,199}$", var.repository_branch)) && !strcontains(var.repository_branch, "..") && !strcontains(var.repository_branch, "//") && !endswith(var.repository_branch, "/") && !endswith(var.repository_branch, ".")
    error_message = "Supply a literal Git branch name."
  }
}

variable "ami_id" {
  description = "Optional deployment-pinned AMI; legacy callers retain automatic lookup"
  type        = string
  default     = null
}

variable "use_pinned_ami" {
  description = "Use the root stack AMI rather than a module-local lookup"
  type        = bool
  default     = false
}

variable "notification_topic_arn" {
  description = "Optional deployment-scoped SNS notification topic"
  type        = string
  default     = ""
}

variable "enable_disaster_recovery" {
  type    = bool
  default = false
}
