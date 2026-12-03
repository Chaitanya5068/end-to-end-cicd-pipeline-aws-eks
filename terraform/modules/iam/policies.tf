# ---------------------------------------
# Resource ARNs
# ---------------------------------------

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition

  ecr_repository_arn = "arn:${local.partition}:ecr:${var.aws_region}:${local.account_id}:repository/${var.ecr_repository_name}"

  eks_cluster_arn = "arn:${local.partition}:eks:${var.aws_region}:${local.account_id}:cluster/${var.eks_cluster_name}"
}

# ---------------------------------------
# Jenkins Custom IAM Policy Document
# ---------------------------------------

data "aws_iam_policy_document" "jenkins" {

  # Authenticate Docker with Amazon ECR

  statement {
    sid    = "ECRAuthentication"
    effect = "Allow"

    actions = [
      "ecr:GetAuthorizationToken"
    ]

    resources = ["*"]
  }

  # Push and pull application images

  statement {
    sid    = "ECRImageManagement"
    effect = "Allow"

    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:DescribeImages",
      "ecr:DescribeRepositories",
      "ecr:ListImages"
    ]

    resources = [
      local.ecr_repository_arn
    ]
  }

  # Discover EKS cluster information

  statement {
    sid    = "EKSClusterAccess"
    effect = "Allow"

    actions = [
      "eks:DescribeCluster"
    ]

    resources = [
      local.eks_cluster_arn
    ]
  }
}

# ---------------------------------------
# Create Jenkins Custom IAM Policy
# ---------------------------------------

resource "aws_iam_policy" "jenkins" {
  name        = "${var.name_prefix}-jenkins-policy"
  description = "Restricted ECR and EKS permissions for Jenkins CI/CD"
  policy      = data.aws_iam_policy_document.jenkins.json

  tags = {
    Name = "${var.name_prefix}-jenkins-policy"
  }
}