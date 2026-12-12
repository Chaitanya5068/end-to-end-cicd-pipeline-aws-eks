# Platform architecture

## Infrastructure topology

```mermaid
flowchart TB
    Local[PowerShell and Terraform] --> AWS
    Browser[Browser] --> ALB
    Git[GitHub] --> Jenkins
    subgraph AWS[AWS deployment]
        SSM[Systems Manager]
        ECR[ECR]
        CW[CloudWatch Logs]
        Firehose[Optional Firehose]
        S3[Private S3 archive and bootstrap assets]
        subgraph VPC[Two-AZ VPC]
            subgraph Public[Public subnets]
                Jenkins[Jenkins EC2 and SonarQube]
                ALB[Application ALB]
                NAT[NAT Gateway]
            end
            subgraph Private[Private subnets]
                Bootstrap[Bootstrap EC2]
                subgraph EKS[EKS private API and managed workers]
                    Controller[ALB controller and Metrics Server]
                    App[Java application pods]
                    Monitoring[Prometheus Grafana Alertmanager]
                end
            end
        end
        SSM --> Jenkins
        SSM --> Bootstrap
        Bootstrap --> Controller
        Bootstrap --> Monitoring
        Jenkins --> ECR
        Jenkins --> App
        ECR --> App
        Controller --> ALB
        ALB --> App
        App --> Monitoring
        Jenkins --> CW
        EKS --> CW
        CW -. Optional subscription .-> Firehose
        Firehose --> S3
        ALB --> S3
        VPC --> S3
        S3 --> Bootstrap
        Private --> NAT
    end
```

The diagram shows logical dependencies and data paths, not physical AWS availability guarantees. The EKS control plane is AWS-managed; the private API is reachable inside the VPC. Public and private subnets span two AZs, but the single NAT gateway is a shared dependency and not highly available across AZ failures.

## Resource design

| Component | Design |
|---|---|
| Deployment identity | Random six-byte ID; resource names derived from it and account context where needed |
| VPC | 10.0.0.0/16; two public and two private subnets; internet gateway and one NAT gateway |
| Jenkins | Public-subnet EC2, no inbound SG rules, minimum 8 GiB RAM and 2 vCPUs, encrypted 50 GiB gp3 |
| Bootstrap | Private EC2, minimum 4 GiB RAM and 2 vCPUs, encrypted 20 GiB gp3; cluster admin through EKS access entry |
| EKS | Private-only API, version 1.36 default, two managed on-demand workers, 30 GiB per worker |
| ECR | Immutable tags, scan on push, encryption, lifecycle retention; force deletion in root stack |
| Application | Non-root Java 21 container, health probes, rolling updates, HPA and PDB |
| Monitoring | Private ClusterIP services, temporary storage, custom dashboard and ten alerts |
| Logging | Private S3 archive, Optional CloudWatch Logs subscriptions via Firehose (disabled by default), VPC and ALB logs, Jenkins report uploads |

Minimum selected capacity is eight vCPUs and 20 GiB combined RAM; configured root volumes total 130 GiB. Actual capacity is selected using EC2 eligibility and offering metadata. Quota headroom is conservative, not a reservation. The current application ConfigMap assumes us-east-1 and dev; other regions require application configuration and compatibility review.

## Provisioning dependencies

1. Provider account restriction, IAM-user check, AZ/instance availability, quota and EBS-encryption preflight.
2. VPC, IAM, S3 archive, ECR and Jenkins infrastructure.
3. EKS cluster, managed nodes, IAM access, native add-ons and controller role.
4. Private bootstrap downloads checksum-verified S3 assets and installs the load balancer controller, Metrics Server and monitoring.
5. SSM readiness associations wait for EKS and monitoring success.
6. Initial-build SSM association starts Jenkins after ECR and monitoring readiness.
7. Jenkins checks out the configured repository branch; Maven tests, SonarQube quality gate, Docker build and Trivy scan precede image push and rollout.
8. Application-readiness association checks rollout and monitoring and writes the ALB URL to SSM Parameter Store.

The pipeline verifies the public application response before declaring its build successful. Rollback is conditional on a previous revision existing; the first deployment has no prior revision.

## Trust boundaries

Jenkins uses its EC2 role for ECR and namespace-scoped EKS access. The bootstrap host has cluster administration privileges; restrict Session Manager access. Jenkins Docker membership is root-equivalent. The local operator supplies sensitive ephemeral AWS provider credentials at runtime, never via Git or EC2 user data. EKS controller IAM uses IRSA. Generated administrative secrets stay on encrypted EC2 storage or in Kubernetes secrets.

This is a demonstration architecture, not a production HA/security certification. See [security review](pre-deployment-security-review.md), [monitoring](monitoring-setup.md) and [logging](centralized-logging.md).

## Reliability and lifecycle controls

The root retains a selected Ubuntu AMI in Terraform state to reduce unintended image changes; AMI refresh and migration require a reviewed replacement plan. Provider locks pin the root AWS and Random packages and include Linux and Windows checksums. Bootstrap uses bounded package retries, stage-specific failures and host locks. Monitoring must pass before the initial Jenkins build. Read-only Jenkins API retries do not resubmit builds or bypass security gates. Destruction uses separate preparation and destroy-only plan guards; recovery requires the original state and identity. See [safe destruction](safe-destruction.md) for the limitations and authorization requirements.

## Root Terraform configuration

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
