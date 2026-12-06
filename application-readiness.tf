resource "aws_ssm_association" "initial_build" {
  name = "AWS-RunShellScript"

  targets {
    key    = "InstanceIds"
    values = [module.jenkins.instance_id]
  }

  parameters = {
    commands         = "flock -n /run/devops-initial-build.lock python3 /opt/devops/scripts/initial-build.py"
    executionTimeout = "9000"
  }

  wait_for_success_timeout_seconds = 9600
  depends_on                       = [aws_ssm_association.monitoring_ready]
}

resource "aws_ssm_association" "application_ready" {
  name = "AWS-RunShellScript"

  targets {
    key    = "InstanceIds"
    values = [aws_instance.bootstrap.id]
  }

  parameters = {
    commands         = "cd /opt/eks-bootstrap && export KUBECONFIG=/root/.kube/config && /usr/local/bin/kubectl -n devops rollout status deployment/devops-java-app --timeout=300s && bash scripts/verify-monitoring.sh"
    executionTimeout = "1800"
  }

  wait_for_success_timeout_seconds = 2100
  depends_on                       = [aws_ssm_association.initial_build]
}

output "application_readiness_association_id" {
  value = aws_ssm_association.application_ready.association_id
}
