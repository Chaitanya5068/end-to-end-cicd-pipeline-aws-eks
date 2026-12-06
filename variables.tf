variable "aws_region" {
  description = "AWS deployment region"
  type        = string
  default     = "us-east-1"
}

variable "log_retention_days" {
  description = "Expiration period for archived logs"
  type        = number
  default     = 30

  validation {
    condition     = var.log_retention_days >= 1 && floor(var.log_retention_days) == var.log_retention_days
    error_message = "Log retention must be a positive whole number of days."
  }
}

variable "enable_infrastructure" {
  description = "Explicit opt-in to unfinished core infrastructure integration testing"
  type        = bool
  default     = false
}

variable "require_free_tier_eligible" {
  description = "Require EC2 Free Tier eligibility metadata; does not guarantee free usage"
  type        = bool
  default     = true
}

variable "jenkins_candidates" {
  description = "Ordered Standard On-Demand x86 instance candidates"
  type        = list(string)
  default     = ["m7i-flex.large", "t3.large"]
}

variable "worker_candidates" {
  description = "Ordered Standard On-Demand x86 worker candidates"
  type        = list(string)
  default     = ["c7i-flex.large", "t3.medium"]
}

variable "eks_cluster_version" {
  description = "EKS Kubernetes version"
  type        = string
  default     = "1.36"
}

variable "prepare_destroy" {
  description = "Explicitly stop Jenkins and prepare Kubernetes resources for destruction"
  type        = bool
  default     = false
}

variable "delete_log_archive" {
  description = "Explicitly authorize deleting the deployment log archive during destruction, never the state bucket"
  type        = bool
  default     = false

  validation {
    condition     = !var.delete_log_archive || var.prepare_destroy
    error_message = "Archive deletion requires explicit destroy preparation."
  }
}
