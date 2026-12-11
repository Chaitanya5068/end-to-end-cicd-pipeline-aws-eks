# BEGIN SOURCE: cloudwatch-dashboard.tf
# Read-only discovery of the controller-owned application ALB after readiness.
# No ALB is managed by Terraform; discovery tolerates an empty result during teardown.
data "aws_lbs" "dashboard_application" {
  tags = {
    "elbv2.k8s.aws/cluster" = module.eks.cluster_name
    "ingress.k8s.aws/stack" = "devops/devops-java-app-ingress"
  }

  depends_on = [aws_ssm_association.application_ready]
}

locals {
  dashboard_name = "${local.name_prefix}-overview"
  dashboard_albs = sort([
    for arn in data.aws_lbs.dashboard_application.arns : split("loadbalancer/", arn)[1]
    if can(regex(":loadbalancer/app/", arn))
  ])
}

locals {
  dashboard_ec2 = [
    ["InstanceId", module.jenkins.instance_id, "Jenkins"],
    ["InstanceId", aws_instance.bootstrap.id, "Bootstrap"],
    ["AutoScalingGroupName", module.eks.worker_asg_name, "EKS workers (group)"]
  ]
  dashboard_metric_specs = concat(
    [
      {
        title = "EC2 CPU utilization (%)"
        stat  = "Average"
        metrics = [
          for target in local.dashboard_ec2 : ["AWS/EC2", "CPUUtilization", target[0], target[1], { label = target[2] }]
        ]
      },
      {
        title = "EC2 status check failures"
        stat  = "Maximum"
        metrics = [
          for target in local.dashboard_ec2 : ["AWS/EC2", "StatusCheckFailed", target[0], target[1], { label = target[2] }]
        ]
      }
    ],
    length(local.dashboard_albs) == 0 ? [] : [
      for metric in [
        ["ALB requests", "RequestCount", "Sum"],
        ["ALB-generated HTTP 5xx", "HTTPCode_ELB_5XX_Count", "Sum"],
        ["Application target HTTP 5xx", "HTTPCode_Target_5XX_Count", "Sum"],
        ["Application target response time (seconds, p95)", "TargetResponseTime", "p95"]
        ] : {
        title = metric[0]
        stat  = metric[2]
        metrics = [
          for alb in local.dashboard_albs : ["AWS/ApplicationELB", metric[1], "LoadBalancer", alb]
        ]
      }
    ],
    length(local.dashboard_albs) == 0 ? [] : [
      {
        title = "ALB healthy targets by target group (minimum)"
        stat  = "Minimum"
        metrics = [
          for alb in local.dashboard_albs : [{
            expression = "SEARCH('{AWS/ApplicationELB,LoadBalancer,TargetGroup} MetricName=\"HealthyHostCount\" LoadBalancer=\"${alb}\"', 'Minimum', 300)"
          }]
        ]
      },
      {
        title = "ALB unhealthy targets by target group (maximum)"
        stat  = "Maximum"
        metrics = [
          for alb in local.dashboard_albs : [{
            expression = "SEARCH('{AWS/ApplicationELB,LoadBalancer,TargetGroup} MetricName=\"UnHealthyHostCount\" LoadBalancer=\"${alb}\"', 'Maximum', 300)"
          }]
        ]
      }
    ],
    var.enable_cost_optimization ? [
      {
        title = "Cost audit Lambda invocations and errors"
        stat  = "Sum"
        metrics = [
          for metric in ["Invocations", "Errors", "Throttles"] : ["AWS/Lambda", metric, "FunctionName", module.cost_optimization[0].function_name]
        ]
      },
      {
        title = "Cost audit Lambda duration (ms)"
        stat  = "Average"
        metrics = [
          ["AWS/Lambda", "Duration", "FunctionName", module.cost_optimization[0].function_name]
        ]
      }
    ] : []
  )
  dashboard_body = jsonencode({
    start          = "-PT3H"
    periodOverride = "inherit"
    widgets = concat(
      [{
        type   = "text"
        x      = 0
        y      = 0
        width  = 24
        height = 3
        properties = {
          markdown = "# DevOps platform overview\nRegion: ${var.aws_region} | Cluster: ${module.eks.cluster_name}\nManaged by Terraform. Missing metric data is not zero. Kubernetes pod/HPA, worker memory and filesystem metrics are available through the private Prometheus/Grafana stack. EC2 CloudWatch Agent currently collects logs only. ${length(local.dashboard_albs) == 0 ? "No matching application ALB discovered; ALB charts omitted." : "Application ALB metrics use controller ownership tags."}"
        }
      }],
      [
        for i, spec in local.dashboard_metric_specs : {
          type   = "metric"
          x      = (i % 2) * 12
          y      = 3 + floor(i / 2) * 6
          width  = 12
          height = 6
          properties = {
            title   = spec.title
            region  = var.aws_region
            view    = "timeSeries"
            period  = 300
            stat    = spec.stat
            stacked = false
            metrics = spec.metrics
          }
        }
      ]
    )
  })
}

resource "aws_cloudwatch_dashboard" "platform" {
  dashboard_name = local.dashboard_name
  dashboard_body = var.prepare_destroy && var.destroy_dashboard_body != null ? var.destroy_dashboard_body : local.dashboard_body
}

output "cloudwatch_dashboard_name" {
  value = aws_cloudwatch_dashboard.platform.dashboard_name
}

output "cloudwatch_dashboard_url" {
  value = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards:name=${aws_cloudwatch_dashboard.platform.dashboard_name}"
}
# END SOURCE: cloudwatch-dashboard.tf

# BEGIN SOURCE: logging.tf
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
# END SOURCE: logging.tf

# BEGIN SOURCE: log-delivery.tf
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
# END SOURCE: log-delivery.tf
