# Required interactive inputs. Credentials are never persisted in plans or state.
variable "aws_region" {
  type     = string
  nullable = false

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]+$", var.aws_region))
    error_message = "Use a valid commercial AWS region name."
  }
}

variable "aws_access_key" {
  type      = string
  sensitive = true
  ephemeral = true
  nullable  = false

  validation {
    condition     = length(trimspace(var.aws_access_key)) > 0 && var.aws_access_key == trimspace(var.aws_access_key)
    error_message = "Supply a nonempty AWS access key ID without surrounding whitespace."
  }
}

variable "aws_secret_key" {
  type      = string
  sensitive = true
  ephemeral = true
  nullable  = false

  validation {
    condition     = length(trimspace(var.aws_secret_key)) > 0 && var.aws_secret_key == trimspace(var.aws_secret_key)
    error_message = "Supply a nonempty AWS secret access key without surrounding whitespace."
  }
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
  description = "Explicitly authorize the AWS integration plan; enter true only after reviewing account, quota and costs"
  type        = bool
  nullable    = false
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
  default     = ["c7i-flex.large", "t3.medium", "t3a.medium"]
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

variable "expected_account_id" {
  description = "Optional independent account restriction; required for saved-plan deployment, not interactive deployment"
  type        = string
  default     = null

  validation {
    condition     = var.expected_account_id == null || can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "Supply the intended 12-digit AWS account ID."
  }
}

variable "repository_branch" {
  description = "Reviewed Git branch used by the Jenkins SCM job"
  type        = string
  default     = "feature/fully-automated-devops-platform"

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9._/-]{0,199}$", var.repository_branch)) && !strcontains(var.repository_branch, "..") && !strcontains(var.repository_branch, "//") && !endswith(var.repository_branch, "/") && !endswith(var.repository_branch, ".")
    error_message = "Supply a literal Git branch name, not a wildcard or expression."
  }
}

variable "enable_firehose" {
  description = "Opt in to Firehose CloudWatch log archival only if the AWS account supports it"
  type        = bool
  default     = false
  nullable    = false
}

variable "additional_update_vcpus" {
  description = "Extra regional vCPU reserve for reviewed replacements or EKS rolling updates; zero for fresh deployment or unchanged capacity"
  type        = number
  default     = 0
  nullable    = false

  validation {
    condition     = var.additional_update_vcpus >= 0 && floor(var.additional_update_vcpus) == var.additional_update_vcpus
    error_message = "Update reserve must be a nonnegative whole number of vCPUs."
  }
}

variable "platform_ami_revision" {
  description = "Explicit image refresh revision; increment only for a reviewed EC2 replacement"
  type        = number
  default     = 0
  nullable    = false

  validation {
    condition     = var.platform_ami_revision >= 0 && floor(var.platform_ami_revision) == var.platform_ami_revision
    error_message = "AMI revision must be a nonnegative integer."
  }
}

variable "destroy_addon_versions" {
  description = "Installed EKS add-on versions preserved during destruction preparation"
  type        = map(string)
  default     = {}
}

variable "destroy_dashboard_body" {
  description = "Existing dashboard JSON preserved during destruction preparation"
  type        = string
  default     = null
}
