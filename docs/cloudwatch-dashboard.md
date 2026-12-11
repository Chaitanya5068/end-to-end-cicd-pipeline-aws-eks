# CloudWatch platform overview

Terraform manages one deployment-specific dashboard. The dashboard name uses the existing random deployment identifier and the URL is published in platform_summary and cloudwatch_dashboard_url. No changes to the EC2 user data, bootstrap assets, worker capacity, IAM, or pod autoscaler are needed.

## Metrics

- EC2 CPU utilization and status failures for Jenkins, bootstrap and the managed worker Auto Scaling group (aggregate).
- Application ALB requests, ALB-generated and target-generated HTTP 5xx, p95 target response time, healthy and unhealthy target counts by target group.
- Cost audit Lambda invocations, errors, throttles and duration when enabled.

ALB discovery uses exact controller cluster and ingress stack tags and runs after the application readiness association. The dashboard does not manage or modify the controller-created ALB. If no matching ALB exists, its charts are omitted; review discovery and replan once the application is ready. No account-wide wildcard ALB metrics are displayed. Metrics may take time to appear and sparse metrics need not report zero values.

CloudWatch Agent currently sends logs rather than memory/disk metrics. Worker memory, disk, pod and HPA metrics remain in Prometheus/Grafana; CloudWatch host memory/disk metric collection is deferred to a separate reviewed change. No paid custom metrics or alarms are added here, but CloudWatch dashboard usage can incur charges according to account-wide usage and AWS pricing.

## Existing deployment

Review a normal plan using the original inputs and original anomaly monitor. Expect one new managed dashboard plus output changes; unrelated updates or replacements must be reviewed and must not be applied inadvertently. Do not change the daily budget unintentionally. After approval and successful apply:

```powershell
terraform output -raw cloudwatch_dashboard_url
terraform output -raw platform_summary
```

Sign into the deployment AWS account. Check the graph dimensions and data against live EC2, EKS, ALB and Lambda resources. No local tunnel is needed for AWS console access. The dashboard is not proof of live metric availability. Live AWS verification is required.

The dashboard is a normal managed resource for final guarded destruction. During preparation, the ALB still exists when the plan is evaluated; dashboard drift is not an allowed preparation change, so reconcile the normal deployment before starting preparation if necessary. After preparation, the ALB data lookup can return an empty list without requiring a replacement ALB.
