# Jenkins and SonarQube setup

The automated root deployment installs Jenkins and SonarQube on EC2, generates protected local credentials, configures Jenkins using JCasC, and creates the SCM pipeline job. See [Jenkins automation](jenkins-automation.md). The initial build is started after EKS and monitoring readiness.

## Pipeline checks

Maven runs Java 21 unit and integration tests. Jenkins publishes JUnit results. SonarQube analyzes the Maven project with explicit scanner parameters; the dedicated quality gate requires A ratings for new-code reliability, security and maintainability and review of all new security hotspots. Jenkins requires an OK quality gate result via the authenticated webhook before building and scanning the Docker image with Trivy. Failed tests, quality gate or critical/high vulnerability scans stop deployment. JUnit and Trivy reports are archived to the configured S3 bucket.

## Administration

Use the [AWS console and private administration guide](secure-browser-access.md). Do not expose Jenkins or SonarQube publicly. The authenticated webhook, quality gate API, JCasC configuration and actual EC2 pipeline execution require live verification. Never disclose generated credentials.
