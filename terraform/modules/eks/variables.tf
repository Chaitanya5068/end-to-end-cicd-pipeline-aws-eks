variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "name_prefix" {
  description = "Resource naming prefix"
  type        = string
  default     = "devops"
}

variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
}

variable "cluster_version" {
  description = "Kubernetes version"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for EKS"
  type        = list(string)
}

variable "cluster_role_arn" {
  description = "EKS cluster IAM role ARN"
  type        = string
}

variable "node_role_arn" {
  description = "EKS worker node IAM role ARN"
  type        = string
}

variable "jenkins_role_arn" {
  description = "Jenkins IAM role ARN"
  type        = string
}

variable "jenkins_security_group_id" {
  description = "Jenkins security group ID"
  type        = string
}

variable "admin_principal_arn" {
  description = "IAM principal authorized to administer EKS"
  type        = string
}

variable "node_group_name" {
  description = "Managed node group name"
  type        = string
}

variable "node_instance_types" {
  description = "Worker node EC2 instance types"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_min_size" {
  description = "Minimum number of worker nodes"
  type        = number
  default     = 2
}

variable "node_desired_size" {
  description = "Desired number of worker nodes"
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Maximum number of worker nodes"
  type        = number
  default     = 2
}

variable "node_disk_size" {
  description = "Worker node storage in GB"
  type        = number
  default     = 30
}

variable "log_retention_days" {
  description = "CloudWatch control plane log retention"
  type        = number
  default     = 7
}

variable "application_namespace" {
  description = "Namespace accessible by Jenkins"
  type        = string
  default     = "devops"
}

variable "pinned_addon_versions" {
  description = "Explicit installed add-on versions during guarded destruction preparation"
  type        = map(string)
  default     = {}
}
