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

variable "deployment_id" {
  description = "Stable deployment ID (YYYYMMDD plus unique lowercase suffix); empty preserves legacy bucket naming"
  type        = string
  default     = ""

  validation {
    condition     = var.deployment_id == "" || can(regex("^[0-9]{8}-[a-z0-9]{4,12}$", var.deployment_id))
    error_message = "Use YYYYMMDD followed by a hyphen and 4 to 12 lowercase alphanumeric characters."
  }
}
