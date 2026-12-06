# End-to-End CI/CD Pipeline on AWS EKS

## Project Overview

An end-to-end DevOps project designed to automate
infrastructure provisioning, application building,
testing, code quality analysis, containerization,
security scanning, Kubernetes deployment and monitoring
on AWS.

The project uses a lightweight Java Spring Boot
application to demonstrate the complete software
delivery lifecycle.

## Technology Stack

| Category | Technologies |
|----------|--------------|
| Cloud | AWS |
| Region | us-east-1 (N. Virginia) |
| Infrastructure as Code | Terraform |
| Programming | Java 21 |
| Framework | Spring Boot |
| Build Tool | Maven |
| Version Control | Git, GitHub |
| CI/CD | Jenkins |
| Code Quality | SonarQube |
| Containerization | Docker |
| Security Scanning | Trivy |
| Container Registry | Amazon ECR |
| Orchestration | Amazon EKS |
| Load Balancing | AWS ALB |
| Monitoring | Prometheus, Grafana |
| Automation | Bash Shell Scripting |

## CI/CD Workflow

Developer
-> GitHub
-> Jenkins
-> Maven Build and Test
-> SonarQube Quality Gate
-> Docker Build
-> Trivy Security Scan
-> Amazon ECR
-> Amazon EKS
-> AWS Application Load Balancer
-> Prometheus and Grafana

## Application Endpoints

| Endpoint | Description |
|----------|-------------|
| / | Application dashboard |
| /api/info | Application information |
| /api/health | Application health |
| /api/version | Application version |
| /actuator/health | Spring Boot health |
| /actuator/health/liveness | Kubernetes liveness |
| /actuator/health/readiness | Kubernetes readiness |
| /actuator/prometheus | Prometheus metrics |

## Local Application Setup

Prerequisites:

- Java 21
- Apache Maven
- Git

Build the application:

```bash
cd application
mvn clean verify
```

Run the application:

```bash
java -jar target/devops-java-app.jar
```

Access the application:

http://localhost:8080

## Security Design

- IAM role-based AWS authentication
- No hardcoded AWS credentials
- Private Kubernetes worker nodes
- Non-root application containers
- Container vulnerability scanning
- SonarQube quality gates
- Terraform remote state management
- Kubernetes health probes

## Project Status

The root Terraform configuration orchestrates infrastructure, Jenkins and SonarQube setup, EKS add-ons, monitoring, initial build and application readiness. The validation workflow checks Terraform, scripts, bootstrap size, monitoring chart and Java 21 tests. Live provisioning, runtime service verification and safe full destruction remain pending. Do not apply this integration branch until the destruction safeguards are ready. The legacy development stack and state bootstrap are retained for recovery/reference.

## Application and Infrastructure Observability

The project includes a Kubernetes-native monitoring
configuration using Prometheus, Grafana and Alertmanager.

### Monitoring Features

- Helm-based monitoring installation.
- Spring Boot Actuator and Micrometer integration.
- Automated application discovery using ServiceMonitor.
- Custom Grafana dashboard with 12 visualization panels.
- 10 application and infrastructure alerting rules.
- HTTP throughput, latency and error-rate monitoring.
- JVM heap and thread monitoring.
- Kubernetes CPU, memory and replica monitoring.
- Private ClusterIP monitoring services.
- Automated monitoring installation and verification.
- Controlled monitoring cleanup.

### Monitoring Validation

| Validation | Result |
|---|---|
| Helm chart lint | Passed |
| Rendered Kubernetes resources | 119 |
| Custom alert rules | 10 validated |
| Grafana dashboard panels | 12 |
| Dashboard PromQL expressions | 16 validated |
| Public monitoring services | 0 |

### Monitoring Automation

| Script | Purpose |
|---|---|
| scripts/install-monitoring.sh | Install monitoring stack |
| scripts/verify-monitoring.sh | Verify monitoring health |
| scripts/uninstall-monitoring.sh | Remove monitoring stack |

For detailed installation and access instructions,
see [Monitoring Setup](docs/monitoring-setup.md).

### Implementation Status

The monitoring configuration has passed offline validation.
Live AWS EKS deployment and runtime verification are pending.


## Root deployment safeguards

The root provider requires the intended AWS account ID through `TF_VAR_expected_account_id` or an equivalent runtime Terraform variable. Never commit account-specific values. The `repository_branch` variable selects the reviewed Jenkins SCM branch; the integration feature branch is the default. EC2 preflight conservatively counts all active regional EC2 vCPUs in addition to the full requested platform capacity, so existing deployments may fail a normal re-plan without spare capacity. Destruction preparation skips this additional capacity check. Live deployment remains on hold.

## Safe destruction

Use the two-stage [safe destruction guide](docs/safe-destruction.md). Never run a direct destroy against a live cluster without preparation. The state bootstrap and backups are outside this cleanup procedure.

## AWS console access

After successful root deployment, `terraform output -json aws_console_urls` lists AWS console entry points and `terraform output application_url` returns the application URL. Administration uses the AWS console Session Manager browser shell; private web dashboards are not directly exposed. See [AWS console and private administration](docs/secure-browser-access.md).

## Repository structure

| Location | Purpose |
|---|---|
| Root Terraform files | Automated platform provisioning and readiness |
| terraform/modules/ | Reusable infrastructure modules |
| terraform/bootstrap/ | Separate protected state bucket configuration |
| terraform/environments/dev/ | Legacy stack retained for recovery only |
| application/ | Java 21 service and tests |
| kubernetes/ | Application and EKS add-on manifests |
| monitoring/ | Helm values, dashboard ConfigMap and alert rules |
| scripts/ | Cloud bootstrap, deployment and cleanup automation |
| tests/ | Offline automation safety tests |
| docs/ | Operational guides |

## Operational guides

- [EC2 bootstrap](docs/ec2-bootstrap.md)
- [Jenkins automation](docs/jenkins-automation.md)
- [EKS orchestration](docs/eks-orchestration.md)
- [EKS add-ons](docs/eks-addons-setup.md)
- [Monitoring](docs/monitoring-setup.md)
- [Centralized logging](docs/centralized-logging.md)
- [Security and cost review](docs/pre-deployment-security-review.md)
- [Safe destruction](docs/safe-destruction.md)
- [Legacy deployment reference](docs/legacy-deployment.md) (recovery only; not the current deployment path)

Live deployment is on hold pending review. No deployment commands are authorized by this README.
