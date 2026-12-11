# AWS console and private administration

After successful deployment, use `terraform output` for individual access URLs, `terraform output -raw platform_summary` for the formatted platform access directory, and `terraform output -json aws_console_urls` for the existing AWS console link map. Sign in to the correct AWS account and region.

The application URL and its health, version and info API links are public through the application ALB. The EKS, ECR, S3, CloudWatch, billing, Backup and SNS links are authenticated AWS console entry points. Backup and SNS outputs are omitted when the corresponding features are disabled. Cost Explorer is account-wide. The CloudWatch console link is not a custom dashboard; the custom dashboard will be implemented separately.

## Private dashboard destinations

| Service | Local URL after port forwarding |
| --- | --- |
| Jenkins | http://localhost:8080 |
| SonarQube | http://localhost:9000 |
| Grafana application dashboard | http://localhost:3000/d/devops-java-app-overview |
| Prometheus | http://localhost:9090 |
| Alertmanager | http://localhost:9093 |

These URLs are reserved local destinations, not live public endpoints. The tunnel launcher is not implemented in this change. Local port availability, authenticated tunnels, Kubernetes port forwarding through the bootstrap instance and service login are prerequisites to actual browser access. The outputs do not start tunnels, check current readiness, expose services or contain credentials.

Use Systems Manager Session Manager in the AWS console to open a browser shell on the authorized Jenkins or private bootstrap instance. No local AWS CLI, Session Manager plugin or Kubernetes tools are required for this shell workflow. The private bootstrap instance has cluster administration tools; Jenkins is namespace-scoped.

Session Manager browser shells do not directly expose private HTTP dashboards. Do not open administrative ports, enable SSH or add an administrative gateway. Never print credentials or secrets. During destroy preparation the application and private browser links and formatted summary are omitted.

## Existing deployment update

Review a normal Terraform plan with the original inputs. This output-only change should introduce output changes, not resource creates, updates or deletes. Do not apply if unexpected resource changes appear. An approved apply is required to persist new outputs in Terraform state; running `terraform output` alone does not update state. A push to the watched feature branch can independently trigger a Jenkins build.
