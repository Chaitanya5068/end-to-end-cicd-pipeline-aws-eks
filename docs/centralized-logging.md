# Centralized logging

The root deployment creates an encrypted private S3 archive with configurable expiration (30 days by default). EC2 CloudWatch Agent collects bootstrap, cloud-init and syslog files; operational log groups retain seven days. VPC Flow Logs deliver directly to S3. Jenkins archives allowlisted JUnit and Trivy reports using its EC2 role.

Application container logs can be inspected using authorized `kubectl logs` from the bootstrap host; they are not centrally archived. Kubernetes events are not centrally archived.

EC2 and EKS control plane log groups have Firehose subscriptions to cloudwatch/ in S3. Records retain the original compressed CloudWatch envelopes. Delivery is forward-only, not a historical export, and may incur additional charges. ALB access logging is enabled during ingress rendering when a log bucket is configured. Both paths require live verification. Jenkins console log collection and delivery require live verification; Kubernetes events and Terraform terminal logs are not automatically archived. Redaction needs review. The EKS subscription currently waits for the cluster module, so early startup logs may not be archived. Do not archive credentials, state, debug traces or secret-bearing reports. Report content must be reviewed before production use.

The bucket refuses destruction while nonempty by default. The [safe destruction guide](safe-destruction.md) requires explicit archive deletion authorization. Live deployment remains on hold. No local AWS CLI is needed; the AWS CLI in report archival runs on EC2.
