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
