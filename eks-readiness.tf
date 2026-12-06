resource "aws_ssm_association" "eks_ready" {
  name = "AWS-RunShellScript"

  targets {
    key    = "InstanceIds"
    values = [aws_instance.bootstrap.id]
  }

  parameters = {
    executionTimeout = "4600"
    commands         = "timeout 4200 bash -c 'while ! test -f /var/log/eks-bootstrap-success; do sleep 15; done' && KUBECONFIG=/root/.kube/config /usr/local/bin/kubectl rollout status daemonset/fluent-bit -n logging --timeout=300s"
  }

  wait_for_success_timeout_seconds = 4800
}

output "eks_readiness_association_id" {
  value = aws_ssm_association.eks_ready.association_id
}

resource "aws_ssm_association" "monitoring_ready" {
  name = "AWS-RunShellScript"

  targets {
    key    = "InstanceIds"
    values = [aws_instance.bootstrap.id]
  }

  parameters = {
    commands         = "timeout 4200 bash -c 'while ! test -f /var/log/monitoring-bootstrap-success; do sleep 15; done'"
    executionTimeout = "4500"
  }

  wait_for_success_timeout_seconds = 4800
  depends_on                       = [aws_ssm_association.eks_ready]
}

output "monitoring_readiness_association_id" {
  value = aws_ssm_association.monitoring_ready.association_id
}
