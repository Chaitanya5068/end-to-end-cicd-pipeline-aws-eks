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
