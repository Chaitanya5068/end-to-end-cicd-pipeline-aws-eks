# DevOps workflow diagrams

These separate diagrams describe the implemented logical design of the AWS EKS portfolio platform, including optional features. They are not evidence of full live acceptance.

[Back to project README](../README.md)

## Jenkins CI/CD workflow

![Jenkins CI/CD stages and quality gates](images/cicd-workflow.svg)

See [Jenkins automation](jenkins-automation.md) and [Jenkins quality gates](jenkins-setup.md).

## Terraform infrastructure automation

![Terraform provisioning and readiness workflow](images/terraform-workflow.svg)

See the [deployment runbook](deployment.md).

## Monitoring and centralized logging

![Prometheus, Grafana, CloudWatch and S3 workflow](images/monitoring-workflow.svg)

See [monitoring](monitoring-setup.md) and [centralized logging](centralized-logging.md).

## Kubernetes autoscaling

![HPA and Cluster Autoscaler workflow](images/autoscaling-workflow.svg)

See the [Cluster Autoscaler guide](autoscaling.md).

## Advanced AWS automation

![Cost optimization, email notifications and disaster recovery workflows](images/advanced-automation.svg)

See [cost optimization](cost-optimization.md), [pipeline notifications](notifications.md) and [disaster recovery](disaster-recovery.md).
