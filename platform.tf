# BEGIN SOURCE: eks-bootstrap.tf
resource "aws_iam_role" "bootstrap" {
  name = "${local.name_prefix}-bootstrap"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  tags = {
    Name = "iam-role-bootstrap"
  }
}

resource "aws_iam_role_policy_attachment" "bootstrap_ssm" {
  role       = aws_iam_role.bootstrap.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "bootstrap" {
  role = aws_iam_role.bootstrap.name
  name = "describe-cluster"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["eks:DescribeCluster"]
      Resource = module.eks.cluster_arn
      }, {
      Effect   = "Allow"
      Action   = ["s3:GetObject"]
      Resource = "${module.logging.bucket_arn}/bootstrap/*"
      }, {
      Effect   = "Allow"
      Action   = ["ssm:PutParameter"]
      Resource = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/${local.name_prefix}/application-url"
    }]
  })
}

resource "aws_iam_instance_profile" "bootstrap" {
  name = "${local.name_prefix}-bootstrap"
  role = aws_iam_role.bootstrap.name

  tags = {
    Name = "iam-profile-bootstrap"
  }
}

resource "aws_eks_access_entry" "bootstrap" {
  cluster_name  = module.eks.cluster_name
  principal_arn = aws_iam_role.bootstrap.arn
  type          = "STANDARD"

  tags = {
    Name = "eks-access-bootstrap"
  }
}

resource "aws_eks_access_policy_association" "bootstrap" {
  cluster_name  = module.eks.cluster_name
  principal_arn = aws_eks_access_entry.bootstrap.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

resource "aws_security_group" "bootstrap" {
  name   = "${local.name_prefix}-bootstrap"
  vpc_id = module.vpc.vpc_id

  tags = {
    Name = "sg-bootstrap"
  }
}

resource "aws_vpc_security_group_egress_rule" "bootstrap" {
  security_group_id = aws_security_group.bootstrap.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"

  tags = {
    Name = "rule-bootstrap-outbound"
  }
}

resource "aws_vpc_security_group_ingress_rule" "bootstrap_api" {
  security_group_id            = module.eks.additional_security_group_id
  referenced_security_group_id = aws_security_group.bootstrap.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443

  tags = {
    Name = "rule-bootstrap-eks-api"
  }
}

resource "aws_instance" "bootstrap" {
  ami                         = terraform_data.platform_ami.output
  instance_type               = coalesce(local.worker_type, "c7i-flex.large")
  subnet_id                   = module.vpc.private_subnet_ids[0]
  associate_public_ip_address = false
  vpc_security_group_ids      = [aws_security_group.bootstrap.id]
  iam_instance_profile        = aws_iam_instance_profile.bootstrap.name
  user_data_replace_on_change = true
  user_data_base64            = local.bootstrap_user_data

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  lifecycle {
    precondition {
      condition     = local.bootstrap_user_data_size <= 16384
      error_message = "Compressed bootstrap user data exceeds EC2 16 KiB limit."
    }
  }

  root_block_device {
    encrypted             = true
    volume_type           = "gp3"
    volume_size           = 20
    delete_on_termination = true

    tags = {
      Name = "ebs-eks-bootstrap"
    }
  }

  depends_on = [
    aws_eks_access_policy_association.bootstrap,
    aws_iam_role_policy.bootstrap,
    aws_iam_role_policy_attachment.bootstrap_ssm,
    aws_vpc_security_group_egress_rule.bootstrap,
    aws_vpc_security_group_ingress_rule.bootstrap_api,
    aws_s3_object.bootstrap_asset,
    module.eks,
    module.vpc
  ]

  tags = {
    Name = "ec2-eks-bootstrap"
  }
}

output "bootstrap_instance_id" {
  value = aws_instance.bootstrap.id
}

locals {
  bootstrap_files = toset(concat(tolist(fileset(path.module, "kubernetes/addons/*.yaml")), tolist(fileset(path.module, "monitoring/helm/*")), tolist(fileset(path.module, "monitoring/manifests/*.yaml")), tolist(fileset(path.module, "monitoring/alerts/*.yaml")), ["kubernetes/autoscaler/values.yaml", "scripts/install-autoscaler.sh", "scripts/test-node-scaling.sh", "kubernetes/namespace.yaml", "scripts/kubectl.sh", "scripts/helm.sh", "scripts/install-eks-addons.sh", "scripts/install-monitoring.sh", "scripts/uninstall-monitoring.sh", "scripts/prepare-destroy.sh", "scripts/verify-monitoring.sh", "scripts/verify-eks-context.sh", "scripts/aws-sdk.py"]))
  bootstrap_user_data = base64gzip(templatefile("${path.module}/terraform/bootstrap-eks.sh.tftpl", {
    region          = var.aws_region
    cluster         = module.eks.cluster_name
    vpc             = module.vpc.vpc_id
    alb_role        = module.eks_addons.alb_controller_role_arn
    bucket          = module.logging.bucket_name
    autoscaler_role = var.enable_cluster_autoscaler ? module.cluster_autoscaler[0].role_arn : ""
    assets          = { for p, object in aws_s3_object.bootstrap_asset : p => { key = object.key, sha256 = filesha256("${path.module}/${p}") } }
  }))
  bootstrap_user_data_size = length(local.bootstrap_user_data) * 3 / 4 - length(regexall("=", local.bootstrap_user_data))
}

output "bootstrap_user_data_size" {
  value = local.bootstrap_user_data_size
}

resource "aws_s3_object" "bootstrap_asset" {
  for_each               = local.bootstrap_files
  bucket                 = module.logging.bucket_name
  key                    = "bootstrap/${filesha256("${path.module}/${each.key}")}/${each.key}"
  source                 = "${path.module}/${each.key}"
  source_hash            = filesha256("${path.module}/${each.key}")
  server_side_encryption = "AES256"
}
# END SOURCE: eks-bootstrap.tf

# BEGIN SOURCE: eks-readiness.tf
resource "aws_ssm_association" "eks_ready" {
  count            = var.prepare_destroy ? 0 : 1
  name             = "AWS-RunShellScript"
  association_name = "${local.name_prefix}-eks-ready"

  targets {
    key    = "InstanceIds"
    values = [aws_instance.bootstrap.id]
  }

  parameters = {
    executionTimeout = "4900"
    commands         = "timeout 4200 bash -c 'while ! test -f /var/log/eks-bootstrap-success; do test ! -f /var/log/eks-bootstrap-failed || exit 1; sleep 15; done' && KUBECONFIG=/root/.kube/config /usr/local/bin/kubectl rollout status deployment/aws-load-balancer-controller -n kube-system --timeout=300s && KUBECONFIG=/root/.kube/config /usr/local/bin/kubectl rollout status deployment/metrics-server -n kube-system --timeout=300s"
  }

  wait_for_success_timeout_seconds = 5100

  tags = {
    Name = "ssm-eks-ready"
  }
}

output "eks_readiness_association_id" {
  value = try(aws_ssm_association.eks_ready[0].association_id, null)
}

resource "aws_ssm_association" "monitoring_ready" {
  count            = var.prepare_destroy ? 0 : 1
  name             = "AWS-RunShellScript"
  association_name = "${local.name_prefix}-monitoring-ready"

  targets {
    key    = "InstanceIds"
    values = [aws_instance.bootstrap.id]
  }

  parameters = {
    commands         = "timeout 6000 bash -c 'while ! test -f /var/log/monitoring-bootstrap-success; do if test -f /var/log/monitoring-bootstrap-failed || test -f /var/log/eks-bootstrap-failed; then tail -n 100 /var/log/eks-bootstrap.log; exit 1; fi; sleep 15; done'"
    executionTimeout = "6300"
  }

  wait_for_success_timeout_seconds = 6600
  depends_on                       = [aws_ssm_association.eks_ready]

  tags = {
    Name = "ssm-monitoring-ready"
  }
}

output "monitoring_readiness_association_id" {
  value = try(aws_ssm_association.monitoring_ready[0].association_id, null)
}

moved {
  from = aws_ssm_association.eks_ready
  to   = aws_ssm_association.eks_ready[0]
}

moved {
  from = aws_ssm_association.monitoring_ready
  to   = aws_ssm_association.monitoring_ready[0]
}
# END SOURCE: eks-readiness.tf

# BEGIN SOURCE: application-readiness.tf
resource "aws_ssm_association" "initial_build" {
  count            = var.prepare_destroy ? 0 : 1
  name             = "AWS-RunShellScript"
  association_name = "${local.name_prefix}-initial-build"

  targets {
    key    = "InstanceIds"
    values = [module.jenkins.instance_id]
  }

  parameters = {
    commands         = "flock -n /run/devops-initial-build.lock python3 /opt/devops/scripts/initial-build.py"
    executionTimeout = "10800"
  }

  wait_for_success_timeout_seconds = 11400
  depends_on                       = [aws_ssm_association.monitoring_ready, module.ecr]

  tags = {
    Name = "ssm-initial-build"
  }
}

resource "aws_ssm_parameter" "application_url" {
  name  = "/${local.name_prefix}/application-url"
  type  = "String"
  value = "PENDING"

  lifecycle {
    ignore_changes = [value]
  }

  tags = {
    Name = "ssm-application-url"
  }
}

resource "aws_ssm_association" "application_ready" {
  count            = var.prepare_destroy ? 0 : 1
  name             = "AWS-RunShellScript"
  association_name = "${local.name_prefix}-application-ready"

  targets {
    key    = "InstanceIds"
    values = [aws_instance.bootstrap.id]
  }

  parameters = {
    commands         = "cd /opt/eks-bootstrap && export AWS_REGION='${var.aws_region}' EKS_CLUSTER='${module.eks.cluster_name}' KUBECONFIG=/root/.kube/config && /usr/local/bin/kubectl -n devops rollout status deployment/devops-java-app --timeout=300s && bash scripts/verify-monitoring.sh && host=$(kubectl -n devops get ingress devops-java-app-ingress -o jsonpath='{.status.loadBalancer.ingress[0].hostname}') && test -n \"$host\" && python3 scripts/aws-sdk.py put-parameter /${local.name_prefix}/application-url \"http://$host\""
    executionTimeout = "2400"
  }

  wait_for_success_timeout_seconds = 2700
  depends_on                       = [aws_ssm_association.initial_build, aws_ssm_parameter.application_url]

  tags = {
    Name = "ssm-application-ready"
  }
}

output "application_readiness_association_id" {
  value = try(aws_ssm_association.application_ready[0].association_id, null)
}

data "aws_ssm_parameter" "application_url" {
  count           = var.prepare_destroy ? 0 : 1
  name            = "/${local.name_prefix}/application-url"
  with_decryption = false
  depends_on      = [aws_ssm_association.application_ready]
}

output "application_url" {
  value = var.prepare_destroy ? null : nonsensitive(data.aws_ssm_parameter.application_url[0].value)
}

moved {
  from = aws_ssm_association.initial_build
  to   = aws_ssm_association.initial_build[0]
}

moved {
  from = aws_ssm_association.application_ready
  to   = aws_ssm_association.application_ready[0]
}
# END SOURCE: application-readiness.tf

# BEGIN SOURCE: platform-access.tf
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
# END SOURCE: platform-access.tf
