resource "aws_security_group" "cluster" {
  name        = "${var.name_prefix}-eks-cluster-sg"
  description = "Additional EKS control plane security group"
  vpc_id      = var.vpc_id

  tags = {
    Name = "sg-eks"
  }
}

resource "aws_vpc_security_group_ingress_rule" "jenkins_api" {
  security_group_id = aws_security_group.cluster.id

  referenced_security_group_id = var.jenkins_security_group_id

  description = "Allow Jenkins to access Kubernetes API"

  ip_protocol = "tcp"
  from_port   = 443
  to_port     = 443

  tags = {
    Name = "rule-jenkins-eks-api"
  }
}
