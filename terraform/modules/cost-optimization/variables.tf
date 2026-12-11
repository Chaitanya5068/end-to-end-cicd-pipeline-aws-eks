variable "name_prefix" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "account_id" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "logs_bucket_name" {
  type = string
}

variable "daily_budget_usd" {
  type = number
}

variable "monthly_budget_usd" {
  type = number
}

variable "email" {
  type      = string
  sensitive = true
}

variable "existing_anomaly_monitor_arn" {
  type    = string
  default = null
}
