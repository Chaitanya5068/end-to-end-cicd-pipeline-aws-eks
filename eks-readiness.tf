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
    commands         = "timeout 4200 bash -c 'while ! test -f /var/log/monitoring-bootstrap-success; do if test -f /var/log/monitoring-bootstrap-failed || test -f /var/log/eks-bootstrap-failed; then tail -n 100 /var/log/eks-bootstrap.log; exit 1; fi; sleep 15; done'"
    executionTimeout = "4500"
  }

  wait_for_success_timeout_seconds = 4800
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
