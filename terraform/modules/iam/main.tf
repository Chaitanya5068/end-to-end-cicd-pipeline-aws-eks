# ---------------------------------------
# AWS Account Information
# ---------------------------------------

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

# ---------------------------------------
# EC2 Trust Policy
# ---------------------------------------

data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# ---------------------------------------
# Jenkins IAM Role
# ---------------------------------------

resource "aws_iam_role" "jenkins" {
  name               = "${var.name_prefix}-jenkins-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json

  tags = {
    Name = "iam-role-jenkins"
  }
}

# ---------------------------------------
# Jenkins Instance Profile
# ---------------------------------------

resource "aws_iam_instance_profile" "jenkins" {
  name = "${var.name_prefix}-jenkins-instance-profile"
  role = aws_iam_role.jenkins.name

  tags = {
    Name = "iam-profile-jenkins"
  }
}

# ---------------------------------------
# Jenkins SSM Permissions
# ---------------------------------------

resource "aws_iam_role_policy_attachment" "jenkins_ssm" {
  role = aws_iam_role.jenkins.name

  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# ---------------------------------------
# Jenkins CloudWatch Permissions
# ---------------------------------------

resource "aws_iam_role_policy_attachment" "jenkins_cloudwatch" {
  role = aws_iam_role.jenkins.name

  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/CloudWatchAgentServerPolicy"
}

# ---------------------------------------
# Jenkins Custom Policy Attachment
# ---------------------------------------

resource "aws_iam_role_policy_attachment" "jenkins_custom" {
  role       = aws_iam_role.jenkins.name
  policy_arn = aws_iam_policy.jenkins.arn
}

# ---------------------------------------
# EKS Cluster Trust Policy
# ---------------------------------------

data "aws_iam_policy_document" "eks_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

# ---------------------------------------
# EKS Cluster IAM Role
# ---------------------------------------

resource "aws_iam_role" "eks_cluster" {
  name               = "${var.name_prefix}-eks-cluster-role"
  assume_role_policy = data.aws_iam_policy_document.eks_assume_role.json

  tags = {
    Name = "iam-role-eks-cluster"
  }
}

# ---------------------------------------
# EKS Cluster Policy
# ---------------------------------------

resource "aws_iam_role_policy_attachment" "eks_cluster" {
  role = aws_iam_role.eks_cluster.name

  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonEKSClusterPolicy"
}

# ---------------------------------------
# EKS Worker Node IAM Role
# ---------------------------------------

resource "aws_iam_role" "eks_node" {
  name               = "${var.name_prefix}-eks-node-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json

  tags = {
    Name = "iam-role-eks-worker"
  }
}

# ---------------------------------------
# EKS Worker Node Policy
# ---------------------------------------

resource "aws_iam_role_policy_attachment" "eks_worker_node" {
  role = aws_iam_role.eks_node.name

  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

# ---------------------------------------
# EKS Node ECR Pull Permissions
# ---------------------------------------

resource "aws_iam_role_policy_attachment" "eks_ecr_pull" {
  role = aws_iam_role.eks_node.name

  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly"
}
