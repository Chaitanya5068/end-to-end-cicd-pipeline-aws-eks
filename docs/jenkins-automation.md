# Jenkins and SonarQube automation

EC2 setup installs Java 21, Jenkins and SonarQube, then runs configure-jenkins.sh as root. The script generates random local secrets, initializes SonarQube via its API, installs Jenkins plugins, configures JCasC and creates a disabled SCM pipeline job. The feature branch is selected intentionally for integration testing; later make the SCM ref configurable. The repository must be readable by EC2.

Secrets are stored on encrypted EC2 storage with restricted permissions, not Terraform outputs or Git. Jenkins can access its own credential files and Docker membership is root-equivalent. Do not run untrusted builds. The Sonar token currently has administrator scope; replace with project-scoped token before production. Plugin versions resolve dynamically and require compatibility testing. SonarQube uses embedded database for demonstration only.

Jenkins build log files are collected by CloudWatch Agent and archived via Firehose. Raw logs may contain sensitive content despite Jenkins credential masking; production redaction and access controls require validation. No secrets should be printed. Log rotation and final flush require testing.

The job remains disabled until EKS orchestration and first-build readiness are implemented. Browser access and secure credential retrieval are pending. Bootstrap success is not yet a Terraform apply readiness gate. Runtime API compatibility, plugin installation, webhook connectivity, JCasC secret resolution and console log delivery have not been tested on EC2. Do not deploy until integration is ready.
