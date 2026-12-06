# Jenkins and SonarQube automation

EC2 setup installs Java 21, Jenkins and SonarQube, then runs configure-jenkins.sh as root. The script generates random local secrets, initializes SonarQube via its API, installs Jenkins plugins, configures JCasC and creates a disabled SCM pipeline job. Terraform supplies the reviewed literal repository_branch to the SCM job; the feature branch is the integration default. Select main explicitly only after the reviewed changes are merged. The repository must be readable by EC2.

Secrets are stored on encrypted EC2 storage with restricted permissions, not Terraform outputs or Git. Jenkins can access its own credential files and Docker membership is root-equivalent. Do not run untrusted builds. The Sonar token currently has administrator scope; replace with project-scoped token before production. Plugin versions resolve dynamically and require compatibility testing. SonarQube uses embedded database for demonstration only.

Jenkins build log files are collected by CloudWatch Agent and archived via Firehose. Raw logs may contain sensitive content despite Jenkins credential masking; production redaction and access controls require validation. No secrets should be printed. Log rotation and final flush require testing.

The job remains disabled until EKS and monitoring readiness. Terraform SSM associations then trigger the initial build and verify application readiness. Use the AWS console Session Manager for private administration; direct web UI access is deferred. Runtime API compatibility, plugin installation, webhook connectivity, JCasC secret resolution and console log delivery have not been tested on EC2. Destruction preparation is implemented and offline tested; live deployment and destruction remain unverified and on hold.

## Initial build recovery

The initial-build runner resumes observation of the last running or successful build rather than submitting a duplicate. A queued build is refused until it starts or is inspected. A failed build remains a failure until the cause is corrected. Only after reviewing the exact failed build and ensuring no other deployment is being scheduled, an authorized operator may use the existing cloud-side lock and run the initial-build script with `--retry-failed BUILD_NUMBER`. This explicit retry checks the latest build number and rejects running, queued or successful builds. Do not run retries during destruction preparation. Inspect SSM execution status before rerunning the readiness association. No live recovery test has been performed.
