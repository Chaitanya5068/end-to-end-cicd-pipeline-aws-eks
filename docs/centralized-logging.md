# Centralized logging

The root deployment creates an encrypted private S3 archive with configurable expiration (30 days by default). EC2 CloudWatch Agent collects bootstrap, cloud-init and syslog files; operational log groups retain seven days. VPC Flow Logs deliver directly to S3. Jenkins archives allowlisted JUnit, JaCoCo and Trivy reports using its EC2 role.

The private cluster installer scripts/install-logging.sh requires AWS_REGION, LOGS_BUCKET, FLUENT_BIT_ROLE_ARN, APPLICATION_LOG_GROUP and a tested FLUENT_BIT_CHART_VERSION. It must run from an authorized cloud bootstrap host. The installer is not yet wired into automatic orchestration. It collects devops namespace container logs only; it does not collect Kubernetes events. Buffering is best effort and not durable across pod replacement.

Pending: CloudWatch-to-S3 delivery for EC2 and EKS control plane logs, ALB access logs, Jenkins console logs, Terraform terminal logs, redaction and runtime delivery verification. Do not archive credentials, state, debug traces or secret-bearing reports. Report content must be reviewed before production use.

The bucket deliberately refuses destruction while nonempty. Full destroy orchestration must stop producers and explicitly resolve archive retention before deleting it. Do not deploy this unfinished branch. No local AWS CLI is needed; the AWS CLI in report archival runs on EC2.
