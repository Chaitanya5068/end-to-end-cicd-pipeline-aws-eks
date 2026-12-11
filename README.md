# End-to-End CI/CD Pipeline on AWS EKS

A portfolio DevOps platform that automates AWS infrastructure provisioning, Java application delivery, security checks, Kubernetes deployment, monitoring and controlled cleanup.

**Status:** Implemented portfolio platform with successful live guarded AWS teardown on 11 December 2026. Terraform reported 132 managed objects destroyed and an empty workload state; the operator confirmed residual-resource checks. Full feature-by-feature live acceptance and measured cost remain unverified. See the [cleanup and cost report](docs/cleanup-report.md).

## Architecture

![Overall AWS EKS project architecture](docs/images/project-architecture.svg)

Terraform provisions a two-AZ VPC, Jenkins EC2 instance, private EKS bootstrap instance, EKS managed worker group, ECR repository, IAM roles and centralized log archive. Jenkins builds and tests the Spring Boot application, checks code quality and container security, then deploys to private EKS workers behind a public application ALB.

- [Architecture and dependency flow](docs/architecture.md)
- [Deployment runbook](docs/deployment.md) — read before any authorized AWS deployment
- [Troubleshooting](docs/troubleshooting.md)
- [Validation and acceptance checklist](docs/validation.md)
- [Safe destruction](docs/safe-destruction.md)
- [Optional Jenkins email notifications](docs/notifications.md)
- [Optional cost optimization](docs/cost-optimization.md)
- [Cluster Autoscaler](docs/autoscaling.md)

## Technology stack

| Area | Technologies |
|---|---|
| Infrastructure | Terraform, AWS VPC, EC2, IAM, EKS, ECR, ALB, SSM |
| Application | Java 21, Spring Boot 4.1.3, Maven, JUnit |
| Delivery | Git, GitHub, Jenkins, SonarQube, Docker, Trivy |
| Orchestration | Kubernetes, Helm, Kustomize, Metrics Server |
| Monitoring | Prometheus, Grafana, Alertmanager, Micrometer |
| Logging | CloudWatch Logs, CloudWatch Agent, optional Firehose, S3, VPC Flow Logs |
| Automation | Bash, Python Boto3, PowerShell, GitHub Actions |

## Project workflow

![End-to-end project lifecycle](docs/images/project-workflow.svg)

## CI/CD workflow

![Jenkins CI/CD stages and quality gates](docs/images/cicd-workflow.svg)

## DevOps tool workflows

<details>
<summary><strong>Terraform infrastructure automation</strong></summary>

![Terraform provisioning and readiness workflow](docs/images/terraform-workflow.svg)

[Deployment runbook](docs/deployment.md)

</details>

<details>
<summary><strong>Monitoring and centralized logging</strong></summary>

![Prometheus, Grafana, CloudWatch and S3 workflow](docs/images/monitoring-workflow.svg)

[Monitoring guide](docs/monitoring-setup.md) · [Logging guide](docs/centralized-logging.md)

</details>

<details>
<summary><strong>Kubernetes autoscaling</strong></summary>

![HPA and Cluster Autoscaler workflow](docs/images/autoscaling-workflow.svg)

[Autoscaling guide](docs/autoscaling.md)

</details>

<details>
<summary><strong>Advanced AWS automation</strong></summary>

![Cost optimization, email notifications and disaster recovery workflows](docs/images/advanced-automation.svg)

[Cost optimization](docs/cost-optimization.md) · [Notifications](docs/notifications.md) · [Disaster recovery](docs/disaster-recovery.md)

</details>

These diagrams show the implemented logical design, including optional features; they are not evidence of full live acceptance.

## Project highlights

- Reusable Terraform modules and deployment-specific resource naming.
- Runtime-only AWS credential inputs, automatic account discovery and quota preflight.
- Private EKS API, private managed workers and SSM-based administration.
- Automated installation of Jenkins, Docker, SonarQube, Trivy and Kubernetes tooling.
- Strict application testing, quality gate and vulnerability scan before ECR publication and deployment.
- Boto3-based AWS API operations without an AWS CLI dependency in the supported root workflow.
- Monitoring readiness, bounded retries, failure diagnostics and conditional application rollback.
- Two-stage guarded teardown through a session-scoped PowerShell interface and explicit recovery mode for interrupted destruction.
- Optional SNS pipeline email notifications, account-level AWS Budgets and scheduled read-only cost audits.
- Kubernetes Cluster Autoscaler integration and deployment-scoped AWS Backup for Jenkins EBS recovery.

## Application endpoints

| Endpoint | Access |
|---|---|
| / | Public application dashboard |
| /api/info | Public application information |
| /api/health | Public application health |
| /api/version | Public deployed version |
| /actuator/health | Internal health |
| /actuator/health/liveness | Internal liveness probe |
| /actuator/health/readiness | Internal readiness probe and ALB health check |
| /actuator/prometheus | Internal metrics |

The public demonstration uses HTTP. Administrative services and Actuator endpoints are not publicly routed.

## Repository layout

| Location | Purpose |
|---|---|
| Root Terraform files | Current automated stack |
| terraform/modules/ | Reusable infrastructure modules |
| application/ | Java service and tests |
| kubernetes/ | Workload and add-on manifests |
| monitoring/ | Helm values, dashboard and alert manifests |
| scripts/ | Installation, delivery, verification and cleanup |
| Development archive | Standalone regression tests and legacy Terraform roots; CI retrieves pinned tests |
| .github/workflows/ | CI validation |
| docs/ | Operational documentation |

### Root Terraform configuration

The active root is consolidated into eight files. All declarations remain in the same root module; module paths and resource addresses are unchanged.

| File | Responsibility |
|---|---|
| `main.tf` | Core modules, AMI selection and preflight |
| `platform.tf` | EKS bootstrap, readiness and platform access |
| `monitoring.tf` | Logging, delivery and CloudWatch dashboard |
| `automation.tf` | Autoscaling, cost controls, notifications and backup |
| `cleanup.tf` | Guarded destruction preparation |
| `providers.tf` | Provider configuration and version constraints |
| `variables.tf` | Runtime input declarations |
| `outputs.tf` | Platform outputs |

## Operating the platform

The current deployment workflow requires only Git, Terraform, PowerShell and a browser locally. The cloud hosts install the other tools. Guarded destruction additionally requires Python 3 and Boto3. AWS CLI is not required for supported root-stack operations. Optional local application development with Java 21 and Maven is separate from infrastructure deployment.

The Terraform provider requires runtime sensitive, ephemeral AWS credential variables and automatically discovers the authenticated AWS account ID. An independent account restriction is optional for interactive use and required by the documented saved-plan deployment procedure. The root also requires explicit integration opt-in. Run terraform init, terraform validate, terraform plan, then review and authorize terraform apply; see the deployment runbook for secure input, saved plans and cleanup. Credentials, account-specific variable values, Terraform state and plans must never be committed. Root state is local by default; the legacy remote backend is separate. Preserve the deployed checkout, dependency lock, variables and state securely.

After an authorized successful deployment, Terraform outputs provide the application URL, instance identifiers and AWS console links. Administration uses the AWS Systems Manager browser shell, not public Jenkins or Grafana ports. Free Tier eligibility does not guarantee free operation.

## Quick start (authorized integration test only)

Use a clean checkout of the reviewed deployment branch, the original state if one exists, and an authorized AWS account. Review the [deployment runbook](docs/deployment.md) and [security and cost review](docs/pre-deployment-security-review.md) first.

```powershell
terraform init -lockfile=readonly
terraform validate
terraform plan
terraform apply
```

The interactive apply prompts for region, runtime credentials and explicit integration opt-in when not supplied already. Review the new plan before approval. Native prompts can echo credentials; the optional masked PowerShell deployment wrapper described in the runbook is safer. No real credentials belong in the repository.

After successful deployment, inspect `terraform output application_url` and the [live acceptance checklist](docs/validation.md). Use the [guarded destruction runbook](docs/safe-destruction.md) after testing, not a raw destroy command.

### Safe destruction (Windows PowerShell)

After exporting required artifacts and reviewing the [safe destruction runbook](docs/safe-destruction.md), use the original deployed checkout and state:

```powershell
. .\scripts\terraform-interface.ps1
terraform destroy
```

The one-time session activation intercepts the root destroy command. The wrapper masks runtime credentials, checks account and region, recovers required cost and notification inputs, preserves deployed dashboard and add-on configuration, and generates guarded preparation and final plans. Archive deletion, disruptive preparation, live SSM verification and final destruction require explicit operator approval. Raw Terraform is not guarded. Retention and interrupted teardown require the documented manual procedure.

After completion, run `terraform state list` and `terraform validate`, then inspect residual project resources and billing in the AWS console. Never delete unrelated resources or the separate state backend.

### Cost and security boundaries

This project uses billable EKS, EC2, EBS, NAT Gateway, ALB, public IPv4, logging and image storage resources. Optional Firehose and data transfer can add charges. Free Tier eligibility does not guarantee free usage. Review current regional pricing, account quota and budget before approval. The single NAT gateway, temporary monitoring storage, HTTP-only application demonstration and privileged bootstrap host are intentional portfolio trade-offs, not production-grade guarantees.

## Additional guides

- [Security and cost review](docs/pre-deployment-security-review.md)
- [EC2 bootstrap](docs/ec2-bootstrap.md)
- [Jenkins and SonarQube](docs/jenkins-automation.md)
- [Jenkins quality gates](docs/jenkins-setup.md)
- [Private EKS orchestration](docs/eks-orchestration.md)
- [EKS add-ons](docs/eks-addons-setup.md)
- [Monitoring](docs/monitoring-setup.md)
- [Centralized logging](docs/centralized-logging.md)
- [AWS console access](docs/secure-browser-access.md)
- [Retired legacy recovery reference](docs/legacy-deployment.md)

- [Pipeline email notifications](docs/notifications.md)
- [Cost optimization](docs/cost-optimization.md)
- [Cluster Autoscaler](docs/autoscaling.md)
- [Disaster recovery](docs/disaster-recovery.md)

## Development archive

The [archive/development branch](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/tree/archive/development) preserves the standalone regression suite and retired Terraform roots. The release tree retains the application tests used by Maven and runtime health checks. CI retrieves the archived regression suite at a pinned commit and runs it against the current checkout; it does not apply AWS infrastructure. Do not delete or migrate legacy state as part of repository cleanup.

## Validation status

GitHub Actions validates Terraform with committed provider locks, bootstrap payloads, automation safeguards, Helm and Maven. See the latest branch workflow for the exact result; CI does not provision AWS resources. See the acceptance checklist for remaining live evidence.

The 11 December 2026 live teardown evidence is summarized in the [cleanup and cost report](docs/cleanup-report.md). The environment-restoration correction passed subsequent offline CI and local Terraform validation but has not been exercised in another live teardown. No current live endpoint, production readiness, full feature acceptance or measured cost claim is made.
