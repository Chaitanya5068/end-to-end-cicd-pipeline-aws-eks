variable "aws_region" {
  description = "AWS deployment region"
  type        = string
}

variable "name_prefix" {
  description = "Prefix for IAM resource names"
  type        = string
  default     = "devops"
}

variable "eks_cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "ecr_repository_name" {
  description = "Name of the ECR repository"
  type        = string
}