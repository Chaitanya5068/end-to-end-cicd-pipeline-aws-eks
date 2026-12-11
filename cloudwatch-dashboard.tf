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
