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
  description = "Enable core infrastructure; leave disabled until orchestration and preflight are implemented"
  type        = bool
  default     = false
}
