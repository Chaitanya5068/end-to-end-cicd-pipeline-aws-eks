resource "aws_flow_log" "vpc" {
  vpc_id               = module.vpc.vpc_id
  traffic_type         = "ALL"
  log_destination_type = "s3"
  log_destination      = "${module.logging.bucket_arn}/infrastructure/vpc"

  depends_on = [module.logging]

  tags = {
    Name = "flowlog-vpc"
  }
}

resource "aws_cloudwatch_log_group" "runtime" {
  for_each          = toset(["ec2"])
  name              = "/devops/${local.name_prefix}/${each.key}"
  retention_in_days = 7

  tags = {
    Name = "cw-ec2"
  }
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
        "${module.logging.bucket_arn}/recovery/releases/*",
        "${module.logging.bucket_arn}/infrastructure/ec2/*"
      ]
    }]
  })
}
