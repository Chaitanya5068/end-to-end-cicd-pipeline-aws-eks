# AWS console and private administration

Use `terraform output -json aws_console_urls` for AWS console links and `terraform output application_url` for the public application after successful deployment. Sign in to the correct AWS account and region.

Use Systems Manager Session Manager in the AWS console to open a browser shell on the authorized Jenkins or private bootstrap instance. No local AWS CLI, Session Manager plugin or Kubernetes tools are required for this workflow. The private bootstrap instance has cluster administration tools; Jenkins is namespace-scoped.

Session Manager provides a shell, not direct access to private HTTP dashboards. Jenkins, SonarQube, Grafana, Prometheus and Alertmanager remain private; direct browser UI access is deferred. Do not expose their ports or add an administrative gateway. Use the public application ALB only for the application. Never print credentials or secrets.

Live console access and deployment readiness require verification after infrastructure provisioning.
