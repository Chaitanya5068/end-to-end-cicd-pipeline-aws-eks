# Pre-deployment Security and Cost Review

## Project

End-to-End CI/CD Pipeline on AWS EKS

## Security Controls

- Private EKS API endpoint.
- Jenkins administration through AWS Systems Manager.
- No inbound rules in the Jenkins security group module.
- Jenkins IMDSv2 enforcement.
- Encrypted Jenkins EBS volume.
- Separate protected legacy state bootstrap; root deployment state must be securely preserved.
- S3 public access blocking.
- State locking for the configured legacy S3 backend.
- ECR immutable image tags.
- ECR scan-on-push configuration.
- Non-root application container.
- Read-only application container filesystem.
- Disabled container privilege escalation.
- Disabled application service account token mounting.
- Namespace-scoped Jenkins deployment access.
- Private monitoring services.

## Credential Handling

AWS credentials must not be committed to Git. The automated root uses sensitive, ephemeral provider inputs, excluded from Terraform state and saved plans. Native CLI prompts can echo input; use private terminal sessions or the masked environment input in the deployment guide. Never use real keys as command-line arguments.

Terraform state, local backend configuration, private
keys, kubeconfig and Docker credentials remain ignored.

The CI credential scan is a basic heuristic scan of tracked files. It does not replace a
dedicated secret scanner or Git history audit.

## EC2 Capacity

The automated root stack chooses eligible x86_64 instances for Jenkins (at least 8 GiB RAM), two EKS workers and one private bootstrap host (each at least 4 GiB RAM). Each has at least two vCPUs; the preflight calculates required vCPUs from the actual selected types. Existing workloads and replacements require additional capacity review. Free Tier eligibility does not guarantee free operation.

## Cost Management

Verify current regional prices using AWS Pricing Calculator.

Cost categories include EKS, EC2, EBS, NAT Gateway, ALB, public IPv4 addresses, ECR, CloudWatch, Firehose, S3, data transfer and applicable taxes. Review current prices before authorizing deployment; no cost measurement has been made.

Use short demonstration sessions and remove
billable infrastructure after testing.

Configure AWS Budgets notifications before deployment.

Budget notifications do not automatically stop charges.

## Remaining Security and Runtime Reviews

- Confirm effective IAM and Kubernetes permissions.
- Confirm worker-node EBS encryption.
- Validate private endpoint connectivity.
- Validate container vulnerability scan results.
- Validate SonarQube quality gate and webhook.
- Validate monitoring and application health.
- Use HTTPS for production deployments.
- Review Jenkins elevated Docker permissions.
- Review ECR image retention and rollback availability.
- Verify actual Terraform plan before applying.

## Deployment Restrictions

Do not apply Terraform until quotas, costs,
security findings and the final plan have been reviewed.

Delete application Ingress and wait for ALB cleanup
before removing the load balancer controller.

Preserve the protected Terraform state bucket.

Static configuration checks are not proof of
runtime security or production readiness.
