variable "aws_region" {
  description = "AWS region for Terraform backend"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project identifier"
  type        = string
  default     = "end-to-end-cicd-pipeline-aws-eks"
}

variable "bucket_prefix" {
  description = "Terraform state bucket prefix"
  type        = string
  default     = "devops-terraform-state"
}
