resource "aws_ssm_association" "eks_ready" {
  name = "AWS-RunShellScript"

  targets {
    key    = "InstanceIds"
    values = [aws_instance.bootstrap.id]
  }

  parameters = {
    commands = "timeout 2400 bash -c 'while ! test -f /var/log/eks-bootstrap-success; do sleep 15; done' && KUBECONFIG=/root/.kube/config /usr/local/bin/kubectl rollout status daemonset/fluent-bit -n logging --timeout=300s"
  }

  wait_for_success_timeout_seconds = 3000
}

output "eks_readiness_association_id" {
  value = aws_ssm_association.eks_ready.association_id
}
