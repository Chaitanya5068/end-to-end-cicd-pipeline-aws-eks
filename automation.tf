# BEGIN SOURCE: autoscaler.tf
# Fixed defaults: no new mandatory interactive input.
variable "enable_cluster_autoscaler" {
  description = "Enable Cluster Autoscaler; defaults to true"
  type        = bool
  default     = true
  nullable    = false
}

locals {
  node_min_size     = 2
  node_desired_size = 2
  node_max_size     = tonumber(terraform_data.worker_capacity.output)
}

# Pin the quota-derived ceiling for the deployment lifetime. A fresh deployment
# recalculates it; preparation must not resize a live node group.
resource "terraform_data" "worker_capacity" {
  input = local.capacity_ceiling

  lifecycle {
    ignore_changes = [input]

    precondition {
      condition     = var.prepare_destroy || local.affordable_workers >= local.node_min_size
      error_message = "Insufficient regional vCPU quota for the minimum two workers and platform instances."
    }
  }
}

module "cluster_autoscaler" {
  count  = var.enable_cluster_autoscaler ? 1 : 0
  source = "./terraform/modules/cluster-autoscaler"

  name_prefix       = local.name_prefix
  cluster_name      = module.eks.cluster_name
  node_group_arn    = module.eks.node_group_arn
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_issuer_url   = module.eks.oidc_issuer_url
}

output "worker_node_limits" {
  value = {
    min     = local.node_min_size
    initial = local.node_desired_size
    max     = local.node_max_size
  }
}
# END SOURCE: autoscaler.tf

# BEGIN SOURCE: cost-optimization.tf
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

module "cost_optimization" {
  count  = var.enable_cost_optimization ? 1 : 0
  source = "./terraform/modules/cost-optimization"

  name_prefix        = local.name_prefix
  aws_region         = var.aws_region
  account_id         = data.aws_caller_identity.current.account_id
  vpc_id             = module.vpc.vpc_id
  logs_bucket_name   = module.logging.bucket_name
  daily_budget_usd   = var.daily_budget_usd
  monthly_budget_usd = var.monthly_budget_usd
  email              = var.notification_email

  depends_on = [terraform_data.foundation_guard, terraform_data.preflight]
}

output "cost_audit_function_name" {
  value = var.enable_cost_optimization ? module.cost_optimization[0].function_name : null
}

output "cost_alert_topic_arn" {
  value = var.enable_cost_optimization ? module.cost_optimization[0].topic_arn : null
}
# END SOURCE: cost-optimization.tf

# BEGIN SOURCE: notifications.tf
variable "enable_notifications" {
  description = "Enable Jenkins SNS email notifications (true/false)"
  type        = bool
  nullable    = false
}

variable "notification_email" {
  description = "Recipient email when enabled; enter none when disabled"
  type        = string
  nullable    = false
  sensitive   = true

  validation {
    condition     = var.enable_notifications ? can(regex("^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$", var.notification_email)) : (var.notification_email == "none" || can(regex("^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$", var.notification_email)))
    error_message = "Supply a valid email when enabled; enter none or a valid email when disabled."
  }
}

module "notifications" {
  count  = var.enable_notifications ? 1 : 0
  source = "./terraform/modules/notifications"

  name_prefix       = local.name_prefix
  email             = var.notification_email
  jenkins_role_name = module.iam.jenkins_role_name

  depends_on = [terraform_data.foundation_guard, terraform_data.preflight]
}

output "notification_topic_arn" {
  description = "SNS topic for Jenkins notifications, null when disabled"
  value       = var.enable_notifications ? module.notifications[0].topic_arn : null
}
# END SOURCE: notifications.tf

# BEGIN SOURCE: disaster-recovery.tf
variable "enable_disaster_recovery" {
  description = "Enable deployment-scoped recovery backups; no mandatory prompt"
  type        = bool
  default     = true
  nullable    = false
}

variable "retained_backup_vault_name" {
  description = "Optional independently managed vault for backups that must survive workload teardown"
  type        = string
  default     = null
}

variable "retained_backup_role_arn" {
  description = "Optional independently managed AWS Backup role retained for recovery point lifecycle"
  type        = string
  default     = null
}

module "disaster_recovery" {
  count  = var.enable_disaster_recovery ? 1 : 0
  source = "./terraform/modules/disaster-recovery"

  name_prefix          = local.name_prefix
  account_id           = data.aws_caller_identity.current.account_id
  region               = var.aws_region
  volume_id            = module.jenkins.root_volume_id
  prepare_destroy      = var.prepare_destroy
  external_vault_name  = var.retained_backup_vault_name
  external_role_arn    = var.retained_backup_role_arn
  enable_notifications = var.enable_notifications
  email                = var.notification_email

  depends_on = [terraform_data.foundation_guard, terraform_data.preflight]
}

output "recovery_backup_vault" {
  value = var.enable_disaster_recovery ? module.disaster_recovery[0].vault_name : null
}

output "recovery_volume_arn" {
  value = var.enable_disaster_recovery ? module.disaster_recovery[0].volume_arn : null
}

output "recovery_backup_role_arn" {
  value = var.enable_disaster_recovery ? module.disaster_recovery[0].role_arn : null
}

output "recovery_backup_plan_id" {
  value = var.enable_disaster_recovery ? module.disaster_recovery[0].plan_id : null
}
# END SOURCE: disaster-recovery.tf
