variable "aws_region" {
  description = "AWS deployment region"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project name"
  type        = string
  default     = "end-to-end-cicd-pipeline-aws-eks"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"
}

variable "vpc_name" {
  description = "VPC name"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
}

variable "availability_zones" {
  description = "Availability zones"
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs"
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "Private subnet CIDRs"
  type        = list(string)
}

variable "enable_nat_gateway" {
  description = "Enable NAT Gateway"
  type        = bool
  default     = true
}

# ---------------------------------------
# IAM and Application Variables
# ---------------------------------------

variable "name_prefix" {
  description = "Prefix for AWS resource names"
  type        = string
  default     = "devops"
}

variable "eks_cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
  default     = "devops-eks-cluster"
}

variable "ecr_repository_name" {
  description = "Name of the ECR repository"
  type        = string
  default     = "devops-java-app"
}

# ---------------------------------------
# Jenkins Configuration
# ---------------------------------------

variable "jenkins_instance_type" {
  description = "Jenkins EC2 instance type"
  type        = string
  default     = "t3.xlarge"
}

variable "jenkins_root_volume_size" {
  description = "Jenkins root EBS volume size"
  type        = number
  default     = 50
}

# ---------------------------------------
# ECR Configuration
# ---------------------------------------

variable "ecr_image_retention_count" {
  description = "Number of tagged ECR images to retain"
  type        = number
  default     = 10
}

variable "ecr_untagged_retention_days" {
  description = "Retention period for untagged images"
  type        = number
  default     = 7
}

variable "ecr_force_delete" {
  description = "Allow deletion of non-empty ECR repository"
  type        = bool
  default     = false
}

# ---------------------------------------
# EKS Configuration
# ---------------------------------------

variable "eks_cluster_version" {
  description = "EKS Kubernetes version"
  type        = string
  default     = "1.36"
}

variable "eks_node_group_name" {
  description = "EKS managed node group name"
  type        = string
  default     = "devops-node-group"
}

variable "eks_node_instance_types" {
  description = "EKS worker instance types"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "eks_node_min_size" {
  description = "Minimum worker nodes"
  type        = number
  default     = 2
}

variable "eks_node_desired_size" {
  description = "Desired worker nodes"
  type        = number
  default     = 2
}

variable "eks_node_max_size" {
  description = "Maximum worker nodes"
  type        = number
  default     = 4
}

variable "eks_node_disk_size" {
  description = "Worker node disk size"
  type        = number
  default     = 30
}

variable "eks_log_retention_days" {
  description = "Control plane log retention"
  type        = number
  default     = 7
}

variable "eks_admin_principal_arn" {
  description = "IAM principal authorized to administer EKS"
  type        = string
}

variable "application_namespace" {
  description = "Application Kubernetes namespace"
  type        = string
  default     = "devops"
}