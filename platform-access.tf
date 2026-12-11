# Access metadata only: no resources, provisioning, credentials or new prompts.
locals {
  platform_application_url = var.prepare_destroy ? null : nonsensitive(data.aws_ssm_parameter.application_url[0].value)
  platform_private_urls = {
    jenkins      = "http://localhost:8080"
    sonarqube    = "http://localhost:9000"
    grafana      = "http://localhost:3000/d/devops-java-app-overview"
    prometheus   = "http://localhost:9090"
    alertmanager = "http://localhost:9093"
  }
  platform_console_urls = {
    eks        = "https://${var.aws_region}.console.aws.amazon.com/eks/home?region=${var.aws_region}#/clusters/${module.eks.cluster_name}"
    ecr        = "https://${var.aws_region}.console.aws.amazon.com/ecr/repositories?region=${var.aws_region}"
    s3         = "https://s3.console.aws.amazon.com/s3/buckets/${module.logging.bucket_name}?region=${var.aws_region}"
    cloudwatch = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}"
    logs       = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#logsV2:log-groups"
    cost       = "https://console.aws.amazon.com/costmanagement/home#/cost-explorer"
    backup     = var.enable_disaster_recovery ? "https://${var.aws_region}.console.aws.amazon.com/backup/home?region=${var.aws_region}#/backupvaults" : null
    sns        = var.enable_notifications || var.enable_cost_optimization ? "https://${var.aws_region}.console.aws.amazon.com/sns/v3/home?region=${var.aws_region}#/topics" : null
    session    = "https://${var.aws_region}.console.aws.amazon.com/systems-manager/session-manager/sessions?region=${var.aws_region}"
  }
}

output "application_health_url" {
  value = var.prepare_destroy ? null : "${local.platform_application_url}/api/health"
}

output "application_version_url" {
  value = var.prepare_destroy ? null : "${local.platform_application_url}/api/version"
}

output "application_info_url" {
  value = var.prepare_destroy ? null : "${local.platform_application_url}/api/info"
}

output "jenkins_url" {
  description = "Private browser URL; requires an active authenticated local port-forward"
  value       = var.prepare_destroy ? null : local.platform_private_urls.jenkins
}

output "sonarqube_url" {
  description = "Private browser URL; requires an active authenticated local port-forward"
  value       = var.prepare_destroy ? null : local.platform_private_urls.sonarqube
}

output "grafana_dashboard_url" {
  description = "Private application dashboard; requires an active authenticated local port-forward"
  value       = var.prepare_destroy ? null : local.platform_private_urls.grafana
}

output "prometheus_url" {
  description = "Private browser URL; requires an active authenticated local port-forward"
  value       = var.prepare_destroy ? null : local.platform_private_urls.prometheus
}

output "alertmanager_url" {
  description = "Private browser URL; requires an active authenticated local port-forward"
  value       = var.prepare_destroy ? null : local.platform_private_urls.alertmanager
}

output "cloudwatch_console_url" {
  value = local.platform_console_urls.cloudwatch
}

output "cloudwatch_logs_url" {
  value = local.platform_console_urls.logs
}

output "eks_console_url" {
  value = local.platform_console_urls.eks
}

output "ecr_console_url" {
  value = local.platform_console_urls.ecr
}

output "s3_reports_url" {
  value = local.platform_console_urls.s3
}

output "cost_dashboard_url" {
  value = local.platform_console_urls.cost
}

output "backup_console_url" {
  value = local.platform_console_urls.backup
}

output "sns_console_url" {
  value = local.platform_console_urls.sns
}

output "platform_summary" {
  description = "Read with terraform output -raw platform_summary; private URLs are tunnel destinations, not public endpoints"
  value       = var.prepare_destroy ? null : <<-EOT
    ====================================================
                    DEVOPS PLATFORM ACCESS
    ====================================================
    AWS region        : ${var.aws_region}
    EKS cluster       : ${module.eks.cluster_name}
    Git branch        : ${var.repository_branch}

    APPLICATION (public ALB)
    Application URL   : ${local.platform_application_url}
    Health API        : ${local.platform_application_url}/api/health
    Version API       : ${local.platform_application_url}/api/version
    Application info  : ${local.platform_application_url}/api/info

    PRIVATE DASHBOARDS (require authenticated tunnels)
    Jenkins           : ${local.platform_private_urls.jenkins}
    SonarQube         : ${local.platform_private_urls.sonarqube}
    Grafana dashboard : ${local.platform_private_urls.grafana}
    Prometheus        : ${local.platform_private_urls.prometheus}
    Alertmanager      : ${local.platform_private_urls.alertmanager}

    Open private dashboards: python scripts/open-dashboard.py all
    Windows login passwords: press 1 (Jenkins), 2 (SonarQube), or 3 (Grafana)

    AWS CONSOLES (AWS sign-in required)
    EKS               : ${local.platform_console_urls.eks}
    ECR repositories  : ${local.platform_console_urls.ecr}
    S3 reports        : ${local.platform_console_urls.s3}
    CloudWatch        : ${local.platform_console_urls.cloudwatch}
    CloudWatch logs   : ${local.platform_console_urls.logs}
    Custom dashboard  : https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards:name=${aws_cloudwatch_dashboard.platform.dashboard_name}
    Cost Explorer     : ${local.platform_console_urls.cost}
    AWS Backup        : ${coalesce(local.platform_console_urls.backup, "Disabled")}
    SNS               : ${coalesce(local.platform_console_urls.sns, "Disabled")}
    Session Manager   : ${local.platform_console_urls.session}
    ====================================================
  EOT
}
