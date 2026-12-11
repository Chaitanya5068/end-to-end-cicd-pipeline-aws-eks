locals {
  # Account-level billed costs, not a project-only budget.
  budget_limits = {
    DAILY   = var.daily_budget_usd
    MONTHLY = var.monthly_budget_usd
  }
  report_arn = "arn:aws:s3:::${var.logs_bucket_name}/cost/*"
}

resource "aws_sns_topic" "cost" {
  name = "${var.name_prefix}-cost-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.cost.arn
  protocol  = "email"
  endpoint  = var.email

  lifecycle {
    precondition {
      condition     = can(regex("^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$", var.email))
      error_message = "Cost optimization needs a valid notification email even when Jenkins notifications are disabled."
    }
  }
}

resource "aws_sns_topic_policy" "cost" {
  arn = aws_sns_topic.cost.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountOwner"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.account_id}:root" }
        Action    = ["sns:GetTopicAttributes", "sns:SetTopicAttributes", "sns:AddPermission", "sns:RemovePermission", "sns:DeleteTopic", "sns:Subscribe", "sns:ListSubscriptionsByTopic", "sns:Publish"]
        Resource  = aws_sns_topic.cost.arn
      },
      {
        Sid       = "BudgetAlerts"
        Effect    = "Allow"
        Principal = { Service = "budgets.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.cost.arn
        Condition = {
          StringEquals = { "aws:SourceAccount" = var.account_id }
          ArnLike      = { "aws:SourceArn" = "arn:aws:budgets::${var.account_id}:budget/${var.name_prefix}-*" }
        }
      },
      {
        Sid       = "AnomalyAlerts"
        Effect    = "Allow"
        Principal = { Service = "costalerts.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.cost.arn
      }
    ]
  })
}

resource "aws_budgets_budget" "spending" {
  for_each     = local.budget_limits
  account_id   = var.account_id
  name         = "${var.name_prefix}-${lower(each.key)}"
  budget_type  = "COST"
  limit_amount = tostring(each.value)
  limit_unit   = "USD"
  time_unit    = each.key

  dynamic "notification" {
    for_each = toset([50, 80, 100])
    content {
      comparison_operator       = "GREATER_THAN"
      threshold                 = notification.value
      threshold_type            = "PERCENTAGE"
      notification_type         = "ACTUAL"
      subscriber_sns_topic_arns = [aws_sns_topic.cost.arn]
    }
  }

  depends_on = [aws_sns_topic_policy.cost, aws_sns_topic_subscription.email]
}

resource "aws_ce_anomaly_monitor" "services" {
  count             = var.existing_anomaly_monitor_arn == null ? 1 : 0
  name              = "${var.name_prefix}-services"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
}

resource "aws_ce_anomaly_subscription" "alerts" {
  name      = "${var.name_prefix}-anomalies"
  frequency = "IMMEDIATE"
  monitor_arn_list = [
    var.existing_anomaly_monitor_arn == null ? aws_ce_anomaly_monitor.services[0].arn : var.existing_anomaly_monitor_arn
  ]

  subscriber {
    type    = "SNS"
    address = aws_sns_topic.cost.arn
  }

  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      match_options = ["GREATER_THAN_OR_EQUAL"]
      values        = [tostring(var.daily_budget_usd)]
    }
  }

  depends_on = [aws_sns_topic_policy.cost, aws_sns_topic_subscription.email]
}

resource "aws_iam_role" "audit" {
  name = "${var.name_prefix}-cost-audit"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_cloudwatch_log_group" "audit" {
  name              = "/aws/lambda/${var.name_prefix}-cost-audit"
  retention_in_days = 7
}

resource "aws_iam_role_policy" "audit" {
  name = "read-only-audit"
  role = aws_iam_role.audit.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ec2:DescribeInstances", "ec2:DescribeVolumes", "ec2:DescribeAddresses",
          "elasticloadbalancing:DescribeLoadBalancers", "elasticloadbalancing:DescribeTargetGroups",
          "elasticloadbalancing:DescribeTargetHealth", "cloudwatch:GetMetricStatistics",
          "ce:GetCostAndUsage"
        ]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = "s3:PutObject"
        Resource = local.report_arn
      },
      {
        Effect   = "Allow"
        Action   = "sns:Publish"
        Resource = aws_sns_topic.cost.arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.audit.arn}:*"
      }
    ]
  })
}

resource "aws_lambda_function" "audit" {
  function_name    = "${var.name_prefix}-cost-audit"
  role             = aws_iam_role.audit.arn
  runtime          = "python3.12"
  handler          = "cost_audit.handler"
  filename         = "${path.module}/cost-audit.zip"
  source_code_hash = filebase64sha256("${path.module}/cost-audit.zip")
  timeout          = 180
  memory_size      = 128

  environment {
    variables = {
      DEPLOYMENT_VPC = var.vpc_id
      REPORT_BUCKET  = var.logs_bucket_name
      ALERT_TOPIC    = aws_sns_topic.cost.arn
      AUDIT_REGION   = var.aws_region
      ACCOUNT_ID     = var.account_id
    }
  }

  depends_on = [aws_iam_role_policy.audit]
}

resource "aws_cloudwatch_event_rule" "audit" {
  for_each = {
    hourly = "rate(1 hour)"
    daily  = "cron(0 12 * * ? *)"
  }

  name                = "${var.name_prefix}-cost-${each.key}"
  schedule_expression = each.value
}

resource "aws_lambda_permission" "events" {
  for_each      = aws_cloudwatch_event_rule.audit
  statement_id  = "AllowEventBridge-${each.key}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.audit.function_name
  principal     = "events.amazonaws.com"
  source_arn    = each.value.arn
}

resource "aws_cloudwatch_event_target" "audit" {
  for_each = aws_cloudwatch_event_rule.audit
  rule     = each.value.name
  arn      = aws_lambda_function.audit.arn
  input    = jsonencode({ mode = each.key })

  depends_on = [aws_lambda_permission.events]
}

output "function_name" {
  value = aws_lambda_function.audit.function_name
}

output "topic_arn" {
  value = aws_sns_topic.cost.arn
}
