resource "aws_iam_role" "firehose_logs" {
  count = var.enable_firehose ? 1 : 0
  name  = "${local.name_prefix}-firehose-logs"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "firehose.amazonaws.com" }
    }]
  })

  tags = {
    Name = "iam-role-firehose"
  }
}

resource "aws_iam_role_policy" "firehose_logs" {
  count = var.enable_firehose ? 1 : 0
  role  = aws_iam_role.firehose_logs[0].name
  name  = "archive-cloudwatch"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetBucketLocation", "s3:ListBucket", "s3:ListBucketMultipartUploads"]
        Resource = module.logging.bucket_arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject", "s3:AbortMultipartUpload"]
        Resource = "${module.logging.bucket_arn}/cloudwatch/*"
      }
    ]
  })
}

resource "aws_kinesis_firehose_delivery_stream" "logs" {
  count       = var.enable_firehose ? 1 : 0
  name        = "${local.name_prefix}-logs"
  destination = "extended_s3"

  extended_s3_configuration {
    role_arn            = aws_iam_role.firehose_logs[0].arn
    bucket_arn          = module.logging.bucket_arn
    prefix              = "cloudwatch/!{timestamp:yyyy/MM/dd}/"
    error_output_prefix = "cloudwatch/errors/!{firehose:error-output-type}/"
    buffering_size      = 5
    buffering_interval  = 60
    compression_format  = "UNCOMPRESSED"
  }

  depends_on = [aws_iam_role_policy.firehose_logs, module.logging]

  tags = {
    Name = "firehose-logs"
  }
}

resource "aws_iam_role" "cloudwatch_delivery" {
  count = var.enable_firehose ? 1 : 0
  name  = "${local.name_prefix}-cloudwatch-delivery"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "logs.amazonaws.com" }
      Condition = {
        ArnLike = {
          "aws:SourceArn" = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"
        }
      }
    }]
  })

  tags = {
    Name = "iam-role-cloudwatch-delivery"
  }
}

resource "aws_iam_role_policy" "cloudwatch_delivery" {
  count = var.enable_firehose ? 1 : 0
  role  = aws_iam_role.cloudwatch_delivery[0].name
  name  = "send-to-firehose"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["firehose:PutRecord", "firehose:PutRecordBatch"]
      Resource = aws_kinesis_firehose_delivery_stream.logs[0].arn
    }]
  })
}

resource "aws_cloudwatch_log_subscription_filter" "archive" {
  for_each = var.enable_firehose ? toset(["ec2", "eks"]) : toset([])

  name            = "central-archive"
  log_group_name  = each.key == "ec2" ? aws_cloudwatch_log_group.runtime["ec2"].name : "/aws/eks/${module.eks.cluster_name}/cluster"
  filter_pattern  = ""
  destination_arn = aws_kinesis_firehose_delivery_stream.logs[0].arn
  role_arn        = aws_iam_role.cloudwatch_delivery[0].arn

  depends_on = [aws_iam_role_policy.cloudwatch_delivery, module.eks]
}

# Preserve addresses for deployments created before Firehose was optional.
moved {
  from = aws_iam_role.firehose_logs
  to   = aws_iam_role.firehose_logs[0]
}

moved {
  from = aws_iam_role_policy.firehose_logs
  to   = aws_iam_role_policy.firehose_logs[0]
}

moved {
  from = aws_kinesis_firehose_delivery_stream.logs
  to   = aws_kinesis_firehose_delivery_stream.logs[0]
}

moved {
  from = aws_iam_role.cloudwatch_delivery
  to   = aws_iam_role.cloudwatch_delivery[0]
}

moved {
  from = aws_iam_role_policy.cloudwatch_delivery
  to   = aws_iam_role_policy.cloudwatch_delivery[0]
}
