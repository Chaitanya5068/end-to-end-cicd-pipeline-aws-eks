variable "name_prefix" {
  type = string
}

variable "account_id" {
  type = string
}

variable "region" {
  type = string
}

variable "volume_id" {
  type = string
}

variable "prepare_destroy" {
  type = bool
}

variable "external_vault_name" {
  type    = string
  default = null
}

variable "external_role_arn" {
  type    = string
  default = null
}

variable "enable_notifications" {
  type = bool
}

variable "email" {
  type      = string
  sensitive = true
}

locals {
  owned_vault = var.external_vault_name == null
  volume_arn  = "arn:aws:ec2:${var.region}:${var.account_id}:volume/${var.volume_id}"
  vault_name  = local.owned_vault ? aws_backup_vault.recovery[0].name : var.external_vault_name
  role_arn    = local.owned_vault ? aws_iam_role.backup[0].arn : var.external_role_arn
  notify      = local.owned_vault && var.enable_notifications
}

resource "aws_backup_vault" "recovery" {
  count         = local.owned_vault ? 1 : 0
  name          = "${var.name_prefix}-recovery"
  force_destroy = false
}

data "aws_backup_vault" "retained" {
  count = local.owned_vault ? 0 : 1
  name  = var.external_vault_name
}

resource "aws_iam_role" "backup" {
  count = local.owned_vault ? 1 : 0
  name  = "${var.name_prefix}-backup"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "backup.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  count      = local.owned_vault ? 1 : 0
  role       = aws_iam_role.backup[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_backup_plan" "daily" {
  name = "${var.name_prefix}-daily"

  rule {
    rule_name         = "daily-jenkins-ebs"
    target_vault_name = local.vault_name
    schedule          = "cron(0 2 * * ? *)"
    start_window      = 60
    completion_window = 180

    lifecycle {
      delete_after = 7
    }

    recovery_point_tags = {
      Deployment = var.name_prefix
      Purpose    = "jenkins-recovery"
    }
  }

  lifecycle {
    precondition {
      condition     = local.owned_vault ? var.external_role_arn == null : can(regex("^arn:aws:iam::${var.account_id}:role/.+$", var.external_role_arn))
      error_message = "Retained vault and same-account persistent backup role must be supplied together."
    }
    precondition {
      condition     = local.owned_vault ? true : data.aws_backup_vault.retained[0].arn == "arn:aws:backup:${var.region}:${var.account_id}:backup-vault:${var.external_vault_name}"
      error_message = "Retained vault must belong to the deployment account and region."
    }
  }
}

# Stop new scheduled assignments during guarded preparation, before any
# destructive apply can proceed. Keep the role alive for backup expiry.
resource "aws_backup_selection" "jenkins" {
  count        = var.prepare_destroy ? 0 : 1
  name         = "${var.name_prefix}-jenkins-ebs"
  plan_id      = aws_backup_plan.daily.id
  iam_role_arn = local.role_arn
  resources    = [local.volume_arn]

  depends_on = [aws_iam_role_policy_attachment.backup]
}

resource "aws_sns_topic" "backup" {
  count = local.notify ? 1 : 0
  name  = "${var.name_prefix}-recovery"
}

resource "aws_sns_topic_subscription" "email" {
  count     = local.notify ? 1 : 0
  topic_arn = aws_sns_topic.backup[0].arn
  protocol  = "email"
  endpoint  = var.email
}

resource "aws_sns_topic_policy" "backup" {
  count = local.notify ? 1 : 0
  arn   = aws_sns_topic.backup[0].arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountOwner"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.account_id}:root" }
        Action    = ["sns:GetTopicAttributes", "sns:SetTopicAttributes", "sns:AddPermission", "sns:RemovePermission", "sns:DeleteTopic", "sns:Subscribe", "sns:ListSubscriptionsByTopic", "sns:Publish"]
        Resource  = aws_sns_topic.backup[0].arn
      },
      {
        Sid       = "BackupAlerts"
        Effect    = "Allow"
        Principal = { Service = "backup.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.backup[0].arn
      }
    ]
  })
}

resource "aws_backup_vault_notifications" "backup" {
  count               = local.notify ? 1 : 0
  backup_vault_name   = local.vault_name
  sns_topic_arn       = aws_sns_topic.backup[0].arn
  backup_vault_events = ["BACKUP_JOB_COMPLETED", "RESTORE_JOB_COMPLETED"]

  depends_on = [aws_sns_topic_policy.backup, aws_sns_topic_subscription.email]
}

output "vault_name" {
  value = local.vault_name
}

output "role_arn" {
  value = local.role_arn
}

output "volume_arn" {
  value = local.volume_arn
}

output "plan_id" {
  value = aws_backup_plan.daily.id
}
