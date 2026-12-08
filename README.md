# End-to-End CI/CD Pipeline on AWS EKS

A portfolio DevOps platform that automates AWS infrastructure provisioning, Java application delivery, security checks, Kubernetes deployment, monitoring and controlled cleanup.

**Status:** Implementation and offline CI validation complete through Phase 11. Phase 12 (live AWS deployment and destruction) is pending successful controlled integration testing. The operational guides are prepared for the future authorized integration test, not evidence of a successful deployment.

## Architecture

Terraform provisions a two-AZ VPC, Jenkins EC2 instance, private EKS bootstrap instance, EKS managed worker group, ECR repository, IAM roles and centralized log archive. Jenkins builds and tests the Spring Boot application, checks code quality and container security, then deploys to private EKS workers behind a public application ALB.

- [Architecture and dependency flow](docs/architecture.md)
- [Deployment runbook](docs/deployment.md) — read before any authorized AWS deployment
- [Troubleshooting](docs/troubleshooting.md)
- [Validation and acceptance checklist](docs/validation.md)
- [Safe destruction](docs/safe-destruction.md)

## Technology stack

| Area | Technologies |
|---|---|
| Infrastructure | Terraform, AWS VPC, EC2, IAM, EKS, ECR, ALB, SSM |
| Application | Java 21, Spring Boot 3.5.8, Maven, JUnit |
| Delivery | Git, GitHub, Jenkins, SonarQube, Docker, Trivy |
| Orchestration | Kubernetes, Helm, Kustomize, Metrics Server |
| Monitoring | Prometheus, Grafana, Alertmanager, Micrometer |
| Logging | CloudWatch Logs, CloudWatch Agent, Firehose, S3, VPC Flow Logs |
| Automation | Bash, Python, PowerShell, GitHub Actions |

## CI/CD workflow

```mermaid
flowchart LR
    Git[GitHub] --> Jenkins[Jenkins]
    Jenkins --> Maven[Maven and JUnit]
    Maven --> Sonar[SonarQube gate]
    Sonar --> Docker[Docker build]
    Docker --> Trivy[Trivy scan]
    Trivy --> ECR[Amazon ECR]
    ECR --> EKS[Private EKS]
    EKS --> ALB[Public application ALB]
    EKS --> Monitor[Prometheus and Grafana]
```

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
| terraform/bootstrap/ | Separate protected legacy state-bucket stack |
| terraform/environments/dev/ | Legacy recovery stack, not the current deployment path |
| application/ | Java service and tests |
| kubernetes/ | Workload and add-on manifests |
| monitoring/ | Helm values, dashboard and alert manifests |
| scripts/ | Installation, delivery, verification and cleanup |
| tests/ | Offline automation and safety tests |
| .github/workflows/ | CI validation |
| docs/ | Operational documentation |

## Operating the platform

The current deployment workflow requires only Git, Terraform, PowerShell and a browser locally. The cloud hosts install the other tools. Optional local application development with Java 21 and Maven is separate from infrastructure deployment.

The Terraform provider requires runtime sensitive, ephemeral AWS credential variables and automatically discovers the authenticated AWS account ID. An independent account restriction is optional for interactive use and required by the documented saved-plan deployment procedure. The root also requires explicit integration opt-in. Run terraform init, terraform validate, terraform plan, then review and authorize terraform apply; see the deployment runbook for secure input, saved plans and cleanup. Credentials, account-specific variable values, Terraform state and plans must never be committed. Root state is local by default; the legacy remote backend is separate. Preserve the deployed checkout, dependency lock, variables and state securely.

After an authorized successful deployment, Terraform outputs provide the application URL, instance identifiers and AWS console links. Administration uses the AWS Systems Manager browser shell, not public Jenkins or Grafana ports. Free Tier eligibility does not guarantee free operation.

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
- [Legacy recovery reference](docs/legacy-deployment.md)

## Validation status

The last implementation commit, [254a8f7](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/commit/254a8f7bcf06e5390aeb51b741a84c06a98a3801), passed [GitHub Actions run 47688596307](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/runs/47688596307), including the nine destruction plan guard scenarios. CI tests do not provision AWS resources. See the acceptance checklist for the remaining live evidence.

No live infrastructure, runtime benchmark, production readiness or verified cost claim is made.
