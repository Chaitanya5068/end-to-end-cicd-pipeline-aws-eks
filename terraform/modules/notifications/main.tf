variable "name_prefix" {
  type = string
}

variable "email" {
  type      = string
  sensitive = true
  nullable  = true
}

variable "jenkins_role_name" {
  type = string
}

resource "aws_sns_topic" "pipeline" {
  name = "${var.name_prefix}-pipeline"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.pipeline.arn
  protocol  = "email"
  endpoint  = var.email

  lifecycle {
    precondition {
      condition     = var.email == null ? false : length(trimspace(var.email)) > 0
      error_message = "Notifications require a recipient email."
    }
  }
}

resource "aws_iam_role_policy" "publish" {
  name = "devops-pipeline-notifications"
  role = var.jenkins_role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sns:Publish"
      Resource = aws_sns_topic.pipeline.arn
    }]
  })
}

output "topic_arn" {
  value      = aws_sns_topic.pipeline.arn
  depends_on = [aws_iam_role_policy.publish, aws_sns_topic_subscription.email]
}
