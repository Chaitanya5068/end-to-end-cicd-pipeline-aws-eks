output "alb_controller_role_arn" {
  description = "IAM role ARN for controller IRSA"
  value       = aws_iam_role.alb_controller.arn

  depends_on = [
    aws_iam_role_policy_attachment.alb_controller
  ]
}

output "alb_controller_role_name" {
  description = "Controller IAM role name"
  value       = aws_iam_role.alb_controller.name
}

output "alb_controller_policy_arn" {
  description = "Controller IAM policy ARN"
  value       = aws_iam_policy.alb_controller.arn
}

output "controller_namespace" {
  description = "Controller Kubernetes namespace"
  value       = var.controller_namespace
}

output "controller_service_account" {
  description = "Controller Kubernetes service account"
  value       = var.controller_service_account
}
