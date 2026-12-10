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
    executionTimeout = "9000"
  }

  wait_for_success_timeout_seconds = 9600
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
    commands         = "cd /opt/eks-bootstrap && export AWS_REGION='${var.aws_region}' EKS_CLUSTER='${module.eks.cluster_name}' KUBECONFIG=/root/.kube/config && /usr/local/bin/kubectl -n devops rollout status deployment/devops-java-app --timeout=300s && bash scripts/verify-monitoring.sh && host=$(kubectl -n devops get ingress devops-java-app-ingress -o jsonpath='{.status.loadBalancer.ingress[0].hostname}') && test -n \"$host\" && aws ssm put-parameter --name /${local.name_prefix}/application-url --type String --value \"http://$host\" --overwrite"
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
