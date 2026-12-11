# BEGIN SOURCE: destroy-preparation.tf
# Explicit two-stage destruction: prepare through SSM, then review a destroy plan.
# These associations never run on ordinary deployment.
resource "aws_iam_role_policy" "bootstrap_cleanup_read" {
  name = "verify-load-balancer-cleanup"
  role = aws_iam_role.bootstrap.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["elasticloadbalancing:DescribeLoadBalancers", "elasticloadbalancing:DescribeTargetGroups"]
      Resource = "*"
    }]
  })
}

resource "aws_ssm_association" "stop_jenkins" {
  count            = var.prepare_destroy ? 1 : 0
  name             = "AWS-RunShellScript"
  association_name = "${local.name_prefix}-stop-jenkins"

  targets {
    key    = "InstanceIds"
    values = [module.jenkins.instance_id]
  }

  parameters = {
    commands         = "timeout 600 cloud-init status --wait && flock -w 600 /run/devops-initial-build.lock bash -c 'systemctl disable --now jenkins && systemctl stop amazon-cloudwatch-agent && test \"$(systemctl show -p ActiveState --value jenkins)\" = inactive'"
    executionTimeout = "1500"
  }

  wait_for_success_timeout_seconds = 1800

  tags = {
    Name = "ssm-stop-jenkins"
  }
}

resource "aws_ssm_association" "prepare_destroy" {
  count            = var.prepare_destroy ? 1 : 0
  name             = "AWS-RunShellScript"
  association_name = "${local.name_prefix}-prepare-destroy"

  targets {
    key    = "InstanceIds"
    values = [aws_instance.bootstrap.id]
  }

  parameters = {
    commands         = "flock -w 60 /run/devops-prepare-destroy.lock bash /opt/eks-bootstrap/scripts/prepare-destroy.sh --confirm '${var.aws_region}' '${module.eks.cluster_name}' '${module.vpc.vpc_id}'"
    executionTimeout = "3600"
  }

  wait_for_success_timeout_seconds = 3900
  depends_on                       = [aws_ssm_association.stop_jenkins, aws_iam_role_policy.bootstrap_cleanup_read]

  tags = {
    Name = "ssm-prepare-destroy"
  }
}

output "destroy_prepared" {
  description = "Preparation association ID after successful execution; not a continuous live health check"
  value       = var.prepare_destroy ? aws_ssm_association.prepare_destroy[0].association_id : null
}
# END SOURCE: destroy-preparation.tf
