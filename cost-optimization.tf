variable "enable_cost_optimization" {
  description = "Enable daily and monthly budget alerts and read-only cost auditing (true/false)"
  type        = bool
  nullable    = false
}

variable "daily_budget_usd" {
  description = "Daily USD spending alert budget; enter 0 if disabled"
  type        = number
  nullable    = false

  validation {
    condition     = var.enable_cost_optimization ? var.daily_budget_usd > 0 : var.daily_budget_usd >= 0
    error_message = "Enter a positive daily budget when cost optimization is enabled."
  }
}

variable "monthly_budget_usd" {
  description = "Monthly USD spending alert budget; enter 0 if disabled"
  type        = number
  nullable    = false

  validation {
    condition     = var.enable_cost_optimization ? var.monthly_budget_usd > 0 : var.monthly_budget_usd >= 0
    error_message = "Enter a positive monthly budget when cost optimization is enabled."
  }
}

variable "existing_cost_anomaly_monitor_arn" {
  description = "Optional existing account service anomaly monitor ARN; reuse if already configured"
  type        = string
  default     = null
}

module "cost_optimization" {
  count  = var.enable_cost_optimization ? 1 : 0
  source = "./terraform/modules/cost-optimization"

  name_prefix                  = local.name_prefix
  aws_region                   = var.aws_region
  account_id                   = data.aws_caller_identity.current.account_id
  vpc_id                       = module.vpc.vpc_id
  logs_bucket_name             = module.logging.bucket_name
  daily_budget_usd             = var.daily_budget_usd
  monthly_budget_usd           = var.monthly_budget_usd
  email                        = var.notification_email
  existing_anomaly_monitor_arn = var.existing_cost_anomaly_monitor_arn

  depends_on = [terraform_data.foundation_guard, terraform_data.preflight]
}

output "cost_audit_function_name" {
  value = var.enable_cost_optimization ? module.cost_optimization[0].function_name : null
}

output "cost_alert_topic_arn" {
  value = var.enable_cost_optimization ? module.cost_optimization[0].topic_arn : null
}
