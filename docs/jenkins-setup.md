# Jenkins CI/CD Pipeline Setup

## Project

End-to-End CI/CD Pipeline on AWS EKS

AWS Region: us-east-1 (N. Virginia)

## Infrastructure

- Ubuntu 24.04 EC2 instance
- Jenkins server: deployment-specific name from Terraform
- Instance type: t3.large (2 vCPUs, 8 GiB RAM)
- Encrypted 50 GB gp3 root volume
- Private Amazon EKS cluster
- Amazon ECR container repository
- IAM instance profile authentication
- AWS Systems Manager Session Manager access

## Installed Tools

- Java 21
- Maven
- Git
- Docker Engine
- Jenkins
- AWS CLI v2
- kubectl
- Helm
- Kustomize
- SonarQube
- Trivy
- Python3

All tools are installed automatically through Terraform
EC2 user-data and shell scripts.

## Bootstrap Verification

Connect to the Jenkins EC2 instance using Session Manager.

Run the following commands on the Linux instance:

    sudo cloud-init status --wait
    sudo tail -n 100 /var/log/devops-bootstrap.log
    sudo test -f /var/log/devops-bootstrap-success
    sudo bash /opt/devops/scripts/verify.sh

## Jenkins Access

Retrieve the Jenkins instance ID from Terraform outputs.

From Windows PowerShell:

    $instanceId = terraform output -raw jenkins_instance_id

    aws ssm start-session --target $instanceId --document-name AWS-StartPortForwardingSession --parameters portNumber=8080,localPortNumber=8080

Open Jenkins in the browser:

    http://localhost:8080

Retrieve the initial Jenkins administrator password
from the EC2 terminal:

    sudo cat /var/lib/jenkins/secrets/initialAdminPassword

Complete the initial Jenkins setup and create an
administrator account.

Configure the built-in node with one executor in Manage Jenkins > Nodes.
The pipeline targets the built-in node and shares this instance with SonarQube.

## Required Jenkins Plugins

- Pipeline
- Pipeline: Declarative
- Git
- GitHub
- Credentials Binding
- JUnit
- SonarQube Scanner for Jenkins

Only trusted repository code should run on this
demonstration Jenkins server.

Docker group access is effectively root-level access.

## SonarQube Access

Open another PowerShell terminal and establish a
separate Session Manager port-forwarding session:

    aws ssm start-session --target $instanceId --document-name AWS-StartPortForwardingSession --parameters portNumber=9000,localPortNumber=9000

Open:

    http://localhost:9000

Complete the initial login and change the default
administrator password immediately.

Create a SonarQube project:

- Project key: devops-java-app
- Project name: DevOps Java Application

Generate a project analysis token.

## Jenkins Credentials

Navigate to:

Manage Jenkins > Credentials > System > Global credentials

Create the following Secret text credentials:

1. sonarqube-token
2. sonarqube-webhook-secret

Use a strong randomly generated webhook secret.

Never commit tokens, passwords or secrets to GitHub.

AWS access keys are not required because Jenkins
uses the EC2 IAM instance profile.

## SonarQube Server Configuration

Navigate to:

Manage Jenkins > System > SonarQube servers

Configure:

- Name: SonarQube
- Server URL: http://127.0.0.1:9000
- Server authentication token: sonarqube-token

## SonarQube Webhook

Navigate to SonarQube project administration
and configure a webhook.

Webhook URL:

    http://host.docker.internal:8080/sonarqube-webhook/

Configure the same webhook secret stored in Jenkins.

The SonarQube Docker container uses the host-gateway
mapping to communicate with Jenkins.

## Quality Gate

The Jenkins pipeline must stop when the SonarQube
quality gate fails.

Recommended new-code quality requirements:

- Coverage: at least 80 percent
- Duplicated lines: no more than 3 percent
- No new reliability or security issues
- Successful Maven unit tests

Configure and verify the applicable quality gate
conditions in SonarQube.

## EKS Prerequisites

Before running the deployment pipeline:

- Provision the EKS cluster and managed node group.
- Verify private EKS API connectivity.
- Create the devops namespace using administrator access.
- Install AWS Load Balancer Controller.
- Configure the ALB IngressClass.
- Install Kubernetes Metrics Server.
- Verify Jenkins namespace-level deployment permissions.

Jenkins must not require cluster-admin privileges.

## Automatic Deployment Targets

Terraform writes the non-secret deployment configuration to
`/etc/devops/deployment.json` during EC2 bootstrap. It contains
`aws_region`, `eks_cluster_name`, `ecr_repository_name` and
`application_namespace`. The Jenkinsfile reads and validates these values
on the built-in node. Do not create manual build parameters for these targets.

Verify the file exists using `sudo test -r /etc/devops/deployment.json`.
The EC2 IAM role supplies AWS authentication; do not copy administrator keys
onto this server. The root-owned configuration is not a security boundary
against users with Docker access.

## Jenkins Pipeline Job

Create a new Jenkins Pipeline job.

Job name:

    devops-java-app-pipeline

Pipeline definition:

    Pipeline script from SCM

SCM:

    Git

Repository URL:

    https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks.git

Branch:

    */main

Script path:

    Jenkinsfile

Run the first build manually after completing all
infrastructure and security prerequisites.

Subsequent builds are triggered through SCM polling.

## Pipeline Stages

1. Checkout
2. Environment Verification
3. Maven Build and Test
4. SonarQube Analysis
5. Quality Gate
6. Docker Build
7. Trivy Security Scan
8. Push Image to Amazon ECR
9. Prepare EKS Deployment
10. Deploy and Smoke Test
11. Deployment Summary

## Security Controls

- IAM role-based AWS authentication
- No hardcoded AWS credentials
- IMDSv2 enforcement
- Encrypted EC2 storage
- SSM-only administrative access
- SonarQube quality gate enforcement
- Authenticated quality gate webhook
- Trivy HIGH and CRITICAL vulnerability scanning
- Immutable ECR image tags
- Non-root application containers
- Namespace-scoped Kubernetes deployment permissions
- Temporary Docker credentials and kubeconfig

## Deployment Strategy

Kustomize renders the Kubernetes manifests using
a unique ECR image tag for each build.

Kubernetes performs rolling deployments with
readiness, startup and liveness probes.

The Horizontal Pod Autoscaler manages application
replicas between 2 and 6 with a CPU target of 70 percent.

## Rollback Strategy

Before deployment, Jenkins records the previous
completed deployment revision and container image.

If deployment or smoke testing fails after the
new image has been applied, Jenkins attempts to
restore the previous deployment revision.

The pipeline remains failed even when rollback succeeds.

Rollback requires an existing deployment revision
and an available container image.

Rollback restores the Deployment pod template,
not every Kubernetes resource.

## Pipeline Artifacts

- JUnit test results
- JaCoCo coverage reports
- Trivy vulnerability scan report
- Jenkins console logs

## Known Limitations

- SonarQube uses an embedded database for demonstration.
- Jenkins and SonarQube share a single EC2 instance.
- Replacing the EC2 instance can remove local Jenkins data.
- SCM polling is used instead of a public GitHub webhook.
- ECR lifecycle policies may remove older rollback images.
- HPA scaling depends on available worker-node capacity.
- Smoke tests validate an application pod through port forwarding.
- Public ALB connectivity requires separate verification.
- Live integration testing is required before production use.

## Cleanup

Remove Kubernetes ingress resources and controller-managed
AWS resources before destroying the EKS infrastructure.

Remove ECR images when appropriate before deleting the repository.

Preserve Terraform state until cleanup is complete.

## SonarQube Scanner Configuration

The Jenkins pipeline uses the Maven SonarQube scanner
with explicit project and coverage parameters.

The sonar-project.properties file is retained as a
reference for standalone SonarScanner CLI usage.
The Maven scanner does not automatically read it.

## Phase 14A.8 Quality Gate Hardening

The Java application uses Spring Boot, Maven, JUnit,
MockMvc and JaCoCo.

### Local Quality Checks

Run the following command before committing application changes:

    mvn -B -ntp -f application/pom.xml clean verify

The Maven verify lifecycle enforces a minimum of
80 percent overall Java line coverage.

The Spring Boot integration tests exercise the
application main method and REST endpoints.

Generated reports:

- application/target/surefire-reports/
- application/target/site/jacoco/index.html
- application/target/site/jacoco/jacoco.xml

### SonarQube Quality Gate

Configure the SonarQube project devops-java-app.

Recommended new-code quality conditions:

- Coverage at least 80 percent.
- Duplicated lines no more than 3 percent.
- Reliability rating A.
- Security rating A.
- Maintainability rating A.
- All new security hotspots reviewed.

Jenkins must receive an OK quality gate result before
building and publishing the Docker image.

The SonarQube token and webhook secret are stored
in Jenkins Credentials, not in Git.

The Maven scanner receives analysis settings directly
from the Jenkins pipeline. The standalone
sonar-project.properties file is not automatically
loaded by the Maven scanner.

### Validation Limitations

Local JaCoCo coverage and SonarQube new-code coverage
are different measurements.

Live SonarQube analysis, quality gate evaluation and
webhook authentication require the deployed Jenkins
and SonarQube services.

The recommended quality gate must be configured or
verified in SonarQube during platform setup.
