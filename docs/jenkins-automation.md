# Jenkins and SonarQube automation

EC2 setup installs Java 21, Jenkins and SonarQube, then runs configure-jenkins.sh as root. The script generates random local secrets, initializes SonarQube via its API, installs Jenkins plugins, configures JCasC and creates a disabled SCM pipeline job. Terraform supplies the reviewed literal repository_branch to the SCM job; the feature branch is the integration default. Select main explicitly only after the reviewed changes are merged. The repository must be readable by EC2.

Secrets are stored on encrypted EC2 storage with restricted permissions, not Terraform outputs or Git. Jenkins can access its own credential files and Docker membership is root-equivalent. Do not run untrusted builds. The Sonar token currently has administrator scope; replace with project-scoped token before production. Plugin versions resolve dynamically and require compatibility testing. SonarQube uses embedded database for demonstration only.

Jenkins build log files are collected by CloudWatch Agent and archived via Firehose. Raw logs may contain sensitive content despite Jenkins credential masking; production redaction and access controls require validation. No secrets should be printed. Log rotation and final flush require testing.

The job remains disabled until EKS and monitoring readiness. Terraform SSM associations then trigger the initial build and verify application readiness. Use the AWS console Session Manager for private administration; direct web UI access is deferred. Runtime API compatibility, plugin installation, webhook connectivity, JCasC secret resolution and console log delivery have not been tested on EC2. Destruction preparation is implemented and offline tested; live deployment and destruction remain unverified and on hold.
