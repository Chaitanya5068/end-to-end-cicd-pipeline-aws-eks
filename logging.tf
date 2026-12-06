resource "aws_flow_log" "vpc" {
  vpc_id               = module.vpc.vpc_id
  traffic_type         = "ALL"
  log_destination_type = "s3"
  log_destination      = "${module.logging.bucket_arn}/infrastructure/vpc"

  depends_on = [module.logging]
}

resource "aws_cloudwatch_log_group" "runtime" {
  for_each          = toset(["ec2", "application"])
  name              = "/devops/${local.name_prefix}/${each.key}"
  retention_in_days = 7
}

resource "aws_iam_role_policy" "jenkins_archive" {
  name = "devops-log-archive"
  role = module.iam.jenkins_role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["s3:PutObject", "s3:AbortMultipartUpload"]
      Resource = [
        "${module.logging.bucket_arn}/cicd/*",
        "${module.logging.bucket_arn}/infrastructure/ec2/*"
      ]
    }]
  })
}

data "aws_iam_policy_document" "fluent_bit_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [module.eks.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${trimprefix(module.eks.oidc_issuer_url, "https://")}:sub"
      values   = ["system:serviceaccount:logging:fluent-bit"]
    }

    condition {
      test     = "StringEquals"
      variable = "${trimprefix(module.eks.oidc_issuer_url, "https://")}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "fluent_bit" {
  name               = "${local.name_prefix}-fluent-bit"
  assume_role_policy = data.aws_iam_policy_document.fluent_bit_trust.json
}

resource "aws_iam_role_policy" "fluent_bit" {
  name = "application-logs"
  role = aws_iam_role.fluent_bit.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:AbortMultipartUpload"]
        Resource = "${module.logging.bucket_arn}/application/*"
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
        Resource = "${aws_cloudwatch_log_group.runtime["application"].arn}:*"
      }
    ]
  })
}
