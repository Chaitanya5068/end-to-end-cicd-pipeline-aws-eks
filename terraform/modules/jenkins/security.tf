resource "aws_security_group" "jenkins" {
  name        = "${var.name_prefix}-jenkins-sg"
  description = "Jenkins security group with SSM-only access"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name_prefix}-jenkins-sg"
  }
}

resource "aws_vpc_security_group_egress_rule" "jenkins_outbound" {
  security_group_id = aws_security_group.jenkins.id

  description = "Allow outbound connectivity"
  cidr_ipv4   = "0.0.0.0/0"
  ip_protocol = "-1"
}