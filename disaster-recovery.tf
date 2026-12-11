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
