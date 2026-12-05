# Jenkins EC2 Automated Bootstrap

## Overview

Terraform provisions an Ubuntu 24.04 LTS EC2 instance
and automatically installs the DevOps tools required
for the end-to-end CI/CD pipeline.

## Infrastructure

- AWS Region: us-east-1
- Instance type: t3.xlarge
- Architecture: Linux AMD64
- Memory: 16 GB
- Root storage: 50 GB gp3
- EBS encryption: enabled
- IMDSv2: required
- Inbound security group rules: none
- Administration: AWS Systems Manager

## Software Configuration

| Tool | Version or installation source |
|---|---|
| Java | OpenJDK 21 |
| Maven | Ubuntu package repository |
| Git | Ubuntu package repository |
| Docker | Official Docker repository |
| Jenkins | Stable LTS repository |
| AWS CLI | Version 2 |
| kubectl | v1.36.7 |
| Helm | v3.22.1 |
| Kustomize | v5.8.3 |
| SonarQube | 26.12.0.136340-community |
| Trivy | Official Trivy repository |
| Python | Ubuntu Python 3 |

## Installation Workflow

1. Terraform renders EC2 user data.
2. EC2 starts and executes the bootstrap script.
3. AWS SSM Agent is installed or enabled.
4. Installation scripts are extracted.
5. Required DevOps tools are installed.
6. Docker and Jenkins services are started.
7. SonarQube container is started.
8. Service readiness checks are executed.
9. Bootstrap success marker is created.

## Security Controls

- Encrypted EC2 root volume.
- IMDSv2 authentication.
- No inbound SSH access.
- IAM instance profile for AWS authentication.
- No static AWS credentials required.
- Helm SHA256 checksum verification.
- kubectl and Kustomize checksum verification.
- Immutable SonarQube container image digest.
- SonarQube bound to localhost.
- LF line endings for Linux shell scripts.
- Bounded Jenkins and SonarQube readiness checks.

Jenkins Docker group membership grants privileged
Docker access. Only trusted pipelines should run
on this server.

## Bootstrap Logs

After deployment, connect through AWS Systems Manager.

Inspect bootstrap progress:

    sudo tail -f /var/log/devops-bootstrap.log

Inspect cloud-init:

    sudo cloud-init status --long

Verify bootstrap completion:

    sudo test -f /var/log/devops-bootstrap-success && echo SUCCESS

Run service verification:

    sudo bash /opt/devops/scripts/verify.sh

Inspect Jenkins:

    sudo systemctl status jenkins
    sudo journalctl -u jenkins -n 100 --no-pager

Inspect Docker:

    sudo systemctl status docker
    sudo docker ps

Inspect SonarQube:

    sudo docker logs --tail 100 sonarqube
    curl http://127.0.0.1:9000/api/system/status

## Service Access

Jenkins and SonarQube are accessed through separate
AWS Systems Manager port-forwarding sessions.

- Jenkins: http://localhost:8080
- SonarQube: http://localhost:9000

## User Data Validation

Previous rendered size: 12436 bytes
Current rendered size: 15489 bytes
Maximum permitted size: 16384 bytes
Remaining capacity: 895 bytes
Utilization: 94.54 percent

Terraform includes a lifecycle precondition that
prevents deployment if the user-data limit is exceeded.

Future expansion may require private S3-based
bootstrap script delivery.

## Local Validation Results

- 13 bootstrap scripts inspected.
- 13 software download URL checks passed.
- 22 Bash scripts passed syntax validation.
- Terraform configuration validation passed.
- Git diff validation passed.
- Terraform plan: 50 additions, 0 changes, 0 deletions.

## Limitations

Actual software installation and service readiness
must be verified after EC2 provisioning.

Repository-installed packages are not all version-pinned.

SonarQube uses an embedded database suitable for
demonstration purposes, not production workloads.

The EC2 root volume is deleted on termination.
Instance replacement can remove Jenkins configuration
and SonarQube data unless they are backed up.

The current Terraform user-data replacement policy
can trigger instance replacement when bootstrap
scripts change.

No development infrastructure has been provisioned
during this validation phase.
