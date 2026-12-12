# End-to-End CI/CD Pipeline on AWS EKS

**Automated cloud infrastructure · DevSecOps · Kubernetes · Observability**

[![CI](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/workflows/validate-infrastructure.yml/badge.svg?branch=main)](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/workflows/validate-infrastructure.yml)
[![Release](https://img.shields.io/github/v/release/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks)](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

![AWS](https://img.shields.io/badge/AWS-232F3E?style=flat&logo=amazonwebservices&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-844FBA?style=flat&logo=terraform&logoColor=white)
![Jenkins](https://img.shields.io/badge/Jenkins-D24939?style=flat&logo=jenkins&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-2496ED?style=flat&logo=docker&logoColor=white)
![Kubernetes](https://img.shields.io/badge/Kubernetes-326CE5?style=flat&logo=kubernetes&logoColor=white)
![Java 21](https://img.shields.io/badge/Java-21-ED8B00?style=flat&logo=openjdk&logoColor=white)
![Prometheus](https://img.shields.io/badge/Prometheus-E6522C?style=flat&logo=prometheus&logoColor=white)
![Grafana](https://img.shields.io/badge/Grafana-F46800?style=flat&logo=grafana&logoColor=white)

## Project overview

A cloud-native DevOps portfolio platform that provisions AWS infrastructure, builds and secures a Java Spring Boot application, deploys it to Amazon EKS, monitors its health and supports controlled infrastructure cleanup.

**Project status:** Implemented DevSecOps portfolio platform with passing automated CI validation and nine completed live acceptance phases reported by the project author. No active public demo endpoint or production-readiness claim. See [testing and validation](#testing-and-validation).

## Problem statement

Manual cloud provisioning and application releases are repetitive, difficult to reproduce and susceptible to configuration errors. Without automated tests, security gates, observability and a controlled cleanup process, deployment failures and unnecessary cloud costs are harder to manage.

## Proposed solution

Combine Infrastructure as Code, automated CI/CD, container security and Kubernetes orchestration in one repeatable platform. Terraform creates the infrastructure, Jenkins delivers the application, and AWS and Kubernetes services provide monitoring, scaling and lifecycle controls. The operator reviews AWS plans and approves billable deployment and destruction.

## Project architecture

![Overall AWS EKS project architecture](docs/images/project-architecture.webp)

The platform uses a two-AZ VPC, Jenkins and SonarQube on EC2, a private bootstrap host, an AWS-managed EKS control plane with private API access, private managed workers, Amazon ECR and a public application ALB. Administrative access uses Systems Manager.

> The overview illustration is a simplified logical view. The implemented topology uses one managed worker group across two AZs; Jenkins performs deployment and ECR supplies container images. See the [detailed architecture](docs/architecture.md) for actual traffic paths, subnet and security boundaries.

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

![End-to-end project lifecycle](docs/images/project-workflow.webp)

Terraform performs preflight checks and provisioning; SSM coordinates bootstrap and readiness. Jenkins polls the reviewed Git branch, runs Maven tests and a SonarQube quality gate, builds and scans the Docker image with Trivy, publishes it to ECR, and deploys to EKS. Rollout and public smoke tests verify the release; monitoring and archival support ongoing operations.

[View all five detailed DevOps workflow diagrams](docs/workflows.md).

## Key features

| Category | Implemented capabilities |
|---|---|
| Infrastructure automation | Reusable Terraform modules, account/quota preflight, deployment-specific resource names |
| Continuous integration | Jenkins SCM polling, Maven build, JUnit tests |
| DevSecOps | SonarQube quality gate and Trivy HIGH/CRITICAL vulnerability gate before image publication |
| Continuous deployment | Docker, immutable ECR tags, Kubernetes rolling updates, smoke tests, conditional rollback |
| Observability | Prometheus, Grafana, Alertmanager, Micrometer, ten custom alert rules |
| Centralized logging | CloudWatch Logs, encrypted S3 archives, optional Firehose, VPC/ALB logs and build reports |
| Scalability | HPA, quota-bounded Cluster Autoscaler, managed worker group |
| Cloud security | Private EKS API and workers, IAM roles, SSM-based administration |
| Cost optimization (optional) | AWS Budgets and scheduled read-only Lambda resource and billing audits |
| Notifications (optional) | SNS pipeline result emails with confirmed subscription |
| Disaster recovery | Scheduled Jenkins EBS backups and versioned release image archives; operator-led recovery |
| Lifecycle management | Two-stage guarded teardown, explicit approvals and recovery mode |

See [testing and validation](#testing-and-validation) for automated test coverage and live acceptance evidence.

## Repository structure

```text
end-to-end-cicd-pipeline-aws-eks/
├── .github/workflows/        # GitHub Actions validation
├── application/              # Spring Boot application and Maven tests
├── docs/                     # Guides, validation and workflow diagrams
│   └── images/               # Seven WebP architecture/workflow images
├── kubernetes/               # Workload and add-on manifests
├── monitoring/               # Helm values, dashboards and alerts
├── scripts/                  # Bootstrap, delivery, verification and cleanup
├── terraform/modules/        # Reusable infrastructure modules
├── Jenkinsfile               # CI/CD pipeline definition
├── main.tf                   # Root infrastructure and preflight
├── platform.tf               # EKS readiness and platform access
├── monitoring.tf             # Logging and dashboard resources
├── automation.tf             # Scaling, budgets, SNS and backup
├── cleanup.tf                # Guarded destruction preparation
├── providers.tf              # Providers and version constraints
├── variables.tf              # Runtime inputs
├── outputs.tf                # Platform outputs
├── LICENSE
└── README.md
```

See the [repository and development guide](docs/repository-guide.md) for the archived regression suite and legacy roots.

## Prerequisites

| Requirement | Purpose |
|---|---|
| Git | Reviewed source checkout |
| Terraform 1.10 or later | Root infrastructure operations; preserve committed provider locks |
| Windows PowerShell | Local workflow and guarded destruction |
| Browser | AWS console and Systems Manager access |
| Authorized AWS account and dedicated IAM user | Approved regional permissions, capacity and budget |
| Python 3 and Boto3 | Guarded destruction and recovery tools |

AWS CLI and Docker Desktop are not required locally for the supported root workflow. Cloud hosts install the delivery and cluster tools. Java 21 and Maven are optional for local application development. Review [deployment requirements](docs/deployment.md) before using AWS.

## Getting started

> **Authorized integration test only.** This stack creates billable AWS resources, including EKS, EC2, NAT Gateway and ALB. Free Tier eligibility does not guarantee zero cost. Review [security and cost boundaries](docs/pre-deployment-security-review.md) and [safe destruction](docs/safe-destruction.md) before applying.

Clone the repository for a fresh authorized test. For an existing deployment, use its original reviewed checkout and state instead.

```powershell
git clone https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks.git
cd end-to-end-cicd-pipeline-aws-eks
terraform init -lockfile=readonly
terraform validate
terraform plan
```

Supply the required runtime inputs, check the target account and region, and review the entire plan and expected charges. The recommended masked credential procedure is in the [deployment runbook](docs/deployment.md); native prompts can echo credentials.

Only after authorization, apply and review the new plan:

```powershell
terraform apply
```

After successful deployment:

```powershell
terraform output application_url
```

Root state is local by default; preserve it securely with the reviewed configuration and dependency lock. Never commit credentials, account-specific variable files, Terraform plans or state. Do not use the archived roots for a new workload.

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

## Security and reliability

- Runtime-only sensitive, ephemeral provider credentials; optional independent account restriction and dedicated IAM roles.
- Private EKS API and managed workers; no publicly exposed Jenkins or monitoring services. Administration via SSM.
- Non-root application container, health probes, pod disruption budget and rolling updates.
- Fail-closed quality and security gates, bounded retries and conditional rollback when a previous deployment revision exists.
- Encrypted archives, scoped backup and explicit retention decisions during cleanup.

The public application demo uses HTTP, a single NAT gateway and temporary monitoring storage. These are portfolio trade-offs, not production security or availability guarantees. See the [security review](docs/pre-deployment-security-review.md) and [architecture](docs/architecture.md).

## Testing and validation

[![CI](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/workflows/validate-infrastructure.yml/badge.svg?branch=main)](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/workflows/validate-infrastructure.yml)

The audited [GitHub Actions run #203](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/runs/48946058726) on commit `9193fb1` completed all **24/24 workflow steps**, with **114 Python regression tests and 8 Java tests passing** (122 Python/Java tests, plus PowerShell guard checks).

| Feature | CI validation and code review |
|---|---|
| AWS infrastructure and IAM | Terraform format, locked-provider initialization and validation passed |
| Java application and health endpoints | 8 Maven/JUnit tests passed, including dashboard, health, probes, version and metrics |
| Jenkins CI/CD, SonarQube, Trivy and deployment | Pipeline stages present; initial-build regression tests and script syntax passed; live quality gate and scanner execution are outside GitHub CI |
| Monitoring and logging | Monitoring Helm lint/render, CloudWatch dashboard rendering and SDK archive upload tests passed |
| HPA and Cluster Autoscaler | Manifest, configuration, quota, load-test helper and autoscaler Helm checks passed |
| Notifications and cost audit | SNS notification logic, topic policies, budget configuration and cost-audit tests passed |
| Application rollback | Conditional rollback implemented in Jenkinsfile; shell syntax passed; live rollback is outside GitHub CI |
| Backup and disaster recovery | Recovery configuration, release checksums, state identity, backup inventory and retention safeguards passed |
| Safe destruction | PowerShell plan guards and mocked preparation/cleanup tests passed |
| Credential security | Runtime credential and tracked-secret pattern checks passed |

### Live AWS acceptance

All nine portfolio acceptance phases are reported complete by the project author: infrastructure deployment, CI/CD and security gates, monitoring and logging, scaling, notifications and cost audit, rollback, disaster recovery, evidence collection and safe destruction.

The recorded live teardown on 11 December 2026 destroyed 132 Terraform-managed objects and left an empty workload state; AWS residual-resource checks were reported complete. Measured AWS expenditure and savings are not documented.

GitHub Actions validates the source and offline test suite; it does not provision AWS or run the complete live Jenkins pipeline. The live completion statement is based on the author's confirmation; the individual runtime logs and screenshots have not been independently reviewed for this documentation update. The specific environment-variable restoration correction has offline validation but no separate live retest record. No production-readiness, zero-cost or guaranteed availability claim is made.

See [feature-level validation evidence](docs/validation.md), [cleanup and cost report](docs/cleanup-report.md) and [latest CI runs](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/workflows/validate-infrastructure.yml).

## Infrastructure cleanup

Before cleanup, export required artifacts, review backup retention and use the original deployed checkout, state and inputs. Read the [guarded destruction runbook](docs/safe-destruction.md).

In the same PowerShell session, activate the guarded interface before invoking destruction:

```powershell
. .\scripts\terraform-interface.ps1
terraform destroy
```

The wrapper requires explicit archive, preparation, live SSM and final plan approvals. Raw Terraform destruction is not guarded. After completion, run `terraform state list` and `terraform validate` and inspect residual resources and billing in the AWS console. Never delete unrelated resources or the separate state backend.

## Project documentation

| Topic | Guides |
|---|---|
| Architecture and delivery | [Architecture](docs/architecture.md) · [Workflow diagrams](docs/workflows.md) · [Jenkins automation](docs/jenkins-automation.md) · [Quality gates](docs/jenkins-setup.md) |
| Deployment and access | [Deployment](docs/deployment.md) · [EC2 bootstrap](docs/ec2-bootstrap.md) · [EKS orchestration](docs/eks-orchestration.md) · [EKS add-ons](docs/eks-addons-setup.md) · [Secure console access](docs/secure-browser-access.md) |
| Observability and scaling | [Monitoring](docs/monitoring-setup.md) · [CloudWatch dashboard](docs/cloudwatch-dashboard.md) · [Centralized logging](docs/centralized-logging.md) · [Autoscaling](docs/autoscaling.md) |
| Advanced automation | [Notifications](docs/notifications.md) · [Cost optimization](docs/cost-optimization.md) · [Disaster recovery](docs/disaster-recovery.md) |
| Operations and evidence | [Security review](docs/pre-deployment-security-review.md) · [Troubleshooting](docs/troubleshooting.md) · [Safe destruction](docs/safe-destruction.md) · [Validation](docs/validation.md) · [Cleanup report](docs/cleanup-report.md) |
| Development | [Repository guide](docs/repository-guide.md) · [Legacy deployment reference](docs/legacy-deployment.md) |

## Future enhancements

Potential improvements, not implemented claims:

- Separate staging and production environments with explicit promotion gates.
- HTTPS application ingress and stronger production network boundaries.
- Highly available egress and persistent monitoring storage.
- Reviewed remote state migration and scoped short-lived AWS authentication.
- Expand reproducible acceptance evidence and record measured recovery objectives and AWS costs for future authorized releases.

## 👨‍💻 Author and License

**Chaitanya Bhosale**

🔗 GitHub: https://github.com/Chaitanya5068

🔗 LinkedIn: https://www.linkedin.com/in/chaitanya-bhosale

Released under the [MIT License](LICENSE).

---

## ⭐ Support

If you found this project useful, consider giving it a ⭐ on GitHub!

---

## 📌 Note

This project is created for **educational purposes** and demonstrates real-world Terraform practices.
