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
| Code Quality | SonarQube, JaCoCo |
| Containerization | Docker |
| Security Scanning | Trivy |
| Container Registry | Amazon ECR |
| Orchestration | Amazon EKS |
| Load Balancing | AWS ALB |
| Monitoring | Prometheus, Grafana |
| Automation | Bash Shell Scripting |

## Planned CI/CD Workflow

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

Under active development.

Completed:
- Local development environment
- Automated installation scripts prepared
- Java Spring Boot application
- Local API and health endpoint validation

Planned:
- Terraform infrastructure provisioning
- Jenkins CI/CD configuration
- Amazon ECR and EKS integration
- Kubernetes deployment
- Prometheus and Grafana monitoring
- Deployment rollback and infrastructure cleanup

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


## Reusable AWS deployment (pre-deployment)

The supported region is currently us-east-1. Use a dedicated deployment checkout
and authorized AWS credentials. Prefer temporary credentials. Terraform and AWS CLI
use the same process environment; do not put secrets in Terraform variables,
backend files, shell history or Jenkins configuration.

For a new deployment, in PowerShell, enter credentials without echoing secrets:

```powershell
$env:AWS_ACCESS_KEY_ID = Read-Host "AWS access key ID"
$env:AWS_SECRET_ACCESS_KEY = Read-Host "AWS secret access key" -MaskInput
$token = Read-Host "Session token (empty for long-lived credentials)" -MaskInput
if ($token) { $env:AWS_SESSION_TOKEN = $token } else {
    Remove-Item Env:AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
}
Remove-Variable token
$env:AWS_REGION = "us-east-1"
aws sts get-caller-identity
```

Use PowerShell 7. Do not continue if the returned identity is not the intended
deployment identity. CloudShell users may instead use its existing session.

For a fresh bootstrap only, generate a stable ID and save it in the ignored
bootstrap terraform.tfvars file:

```powershell
$id = (Get-Date -Format yyyyMMdd) + "-" + ([guid]::NewGuid().ToString("N").Substring(0,8))
```

Set `deployment_id` to this value once. Never regenerate it for an existing
deployment. The empty default preserves the legacy bucket naming scheme.
Do not set a new ID against an existing bootstrap state. Preserve that state
and its bucket. The bootstrap output `backend_config` provides the bucket,
region, state key, locking and allowed account settings for the dev backend.
The generated backend must remain ignored by Git.

The default EC2 sizing is one t3.large Jenkins server and two t3.medium
workers (6 vCPUs total). Check regional quota, available capacity and EBS
encryption before provisioning. Configure one Jenkins executor and use the
Terraform cluster and repository outputs as Jenkins build parameters.

The current implementation is intended for one active deployment per AWS
account and region with default resource names. Separate buckets alone do
not isolate AWS resource names. Full concurrent deployment isolation and
automatic backend generation are not yet validated.

After the session, clear process credentials:

```powershell
Remove-Item Env:AWS_ACCESS_KEY_ID,Env:AWS_SECRET_ACCESS_KEY,Env:AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
```

Do not delete shared AWS profiles or existing Terraform state as part of
credential cleanup. Preserve secure access for future plan and destroy operations.
