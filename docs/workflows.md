# DevOps workflow diagrams

These separate diagrams describe the implemented logical design of the AWS EKS portfolio platform, including optional features. All nine live acceptance phases have been reported complete by the operator. The diagrams are illustrative, not independent runtime evidence. See [validation](validation.md) for recorded results and evidence boundaries.

[Back to project README](../README.md)

## Jenkins CI/CD workflow

![Jenkins CI/CD stages and quality gates](images/cicd-workflow.webp)

> Note: Separate staging, production promotion and manual approval stages are conceptual. The implemented Jenkins pipeline targets a single configured EKS deployment.

See [Jenkins automation](jenkins-automation.md) and [Jenkins quality gates](jenkins-setup.md).

## Terraform infrastructure automation

![Terraform provisioning and readiness workflow](images/terraform-workflow.webp)

See the [deployment runbook](deployment.md).

## Monitoring and centralized logging

![Prometheus, Grafana, CloudWatch and S3 workflow](images/monitoring-workflow.webp)

See [monitoring](monitoring-setup.md) and [centralized logging](centralized-logging.md).

## Kubernetes autoscaling

![HPA and Cluster Autoscaler workflow](images/autoscaling-workflow.webp)

See the [Cluster Autoscaler guide](autoscaling.md).

## Advanced AWS automation

![Cost optimization, email notifications and disaster recovery workflows](images/advanced-automation.webp)

See [cost optimization](cost-optimization.md), [pipeline notifications](notifications.md) and [disaster recovery](disaster-recovery.md).
