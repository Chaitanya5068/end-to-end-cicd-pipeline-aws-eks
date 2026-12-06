# Automated root deployment runbook

**Phase 12 remains on hold.** The following is a future integration-test procedure, not authorization to provision resources. No live results have been recorded.

## Before deployment

- Use the reviewed feature branch and commit, with a clean working tree and no conflicting state or backend configuration. Preserve any local changes and existing state before switching branches.
- Use the repository root, not terraform/environments/dev or terraform/bootstrap. The root uses local state by default; never discard it or deploy again from a fresh clone to recover an existing stack.
- Local requirements: Git, PowerShell, Terraform (minimum 1.10; CI uses 1.17.2) and a browser. AWS CLI, Docker Desktop, Java, Maven, kubectl, Helm and Session Manager plugin are not required locally.
- Confirm the intended AWS account, authorized dedicated IAM user, regional permissions, two usable AZs, compatible instance types, EBS encryption-by-default and available Standard On-Demand quota.
- Review current regional prices and budget notifications. Free Tier instance metadata is not an entitlement to free EKS, NAT, ALB or other services.
- Use us-east-1 for the first test because the application ConfigMap currently fixes that region. Confirm EKS version and chart compatibility.
- Prepare [safe destruction](safe-destruction.md) before the first apply.

## Runtime inputs

| Terraform input | Value or default |
|---|---|
| expected_account_id | Required; intended 12-digit account, supplied locally |
| aws_region | us-east-1 |
| enable_infrastructure | false; explicit opt-in required for integration test |
| repository_branch | feature/fully-automated-devops-platform |
| eks_cluster_version | 1.36 |
| require_free_tier_eligible | true |
| jenkins_candidates | m7i-flex.large, t3.large |
| worker_candidates | c7i-flex.large, t3.medium |
| log_retention_days | 30 |
| prepare_destroy | false for deployment |
| delete_log_archive | false for deployment |

Do not commit variable values containing account-specific data. Do not use root credentials or credentials belonging to another account. Supply the authorized access key and secret as environment variables in a dedicated PowerShell process. Do not paste keys into commands, screenshots, transcripts or chat.

Example runtime setup (only after the hold is lifted):

```powershell
$ErrorActionPreference = 'Stop'
$env:TF_VAR_expected_account_id = Read-Host 'Intended AWS account ID'
if ($env:TF_VAR_expected_account_id -notmatch '^[0-9]{12}$') { throw 'Invalid account ID' }
Remove-Item Env:AWS_PROFILE,Env:AWS_DEFAULT_PROFILE,Env:AWS_SESSION_TOKEN,Env:AWS_SECURITY_TOKEN -ErrorAction SilentlyContinue
$env:AWS_CONFIG_FILE = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$env:AWS_SHARED_CREDENTIALS_FILE = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$env:AWS_EC2_METADATA_DISABLED = 'true'
$env:AWS_REGION = 'us-east-1'
$env:AWS_DEFAULT_REGION = 'us-east-1'
$env:AWS_ACCESS_KEY_ID = [System.Net.NetworkCredential]::new('', (Read-Host 'Access key ID' -AsSecureString)).Password
$env:AWS_SECRET_ACCESS_KEY = [System.Net.NetworkCredential]::new('', (Read-Host 'Secret access key' -AsSecureString)).Password
```

These credentials remain available to the current process and its children; do not share that session. Terraform checks the expected account with the AWS provider. No account identifier or key is embedded in this example.

## Review the plan

From the intended root checkout:

```powershell
git status --short
git rev-parse HEAD
terraform init -input=false
if ($LASTEXITCODE -ne 0) { throw 'Terraform init failed' }
terraform validate
if ($LASTEXITCODE -ne 0) { throw 'Terraform validate failed' }
terraform plan -input=false -var="enable_infrastructure=true" -var="prepare_destroy=false" -var="delete_log_archive=false" -out=deployment.tfplan
if ($LASTEXITCODE -ne 0) { throw 'Terraform plan failed' }
terraform show deployment.tfplan
```

Inspect the actual plan for account, region, selected instances, public exposure, resource creation, changes to existing infrastructure and cost. Do not apply a plan that contains unexpected changes. A conservative quota check may reject a re-plan of an existing deployment; do not bypass it. Keep the generated provider lock file with the reviewed checkout. Treat saved plans and state as sensitive.

Only after explicit approval of the saved plan, run **separately**:

```powershell
terraform apply deployment.tfplan
```

An interrupted or failed apply can leave billable resources. Preserve state, inspect the AWS console and follow the [troubleshooting](troubleshooting.md) and [safe destruction](safe-destruction.md) guides. Do not re-clone, reset state or repeatedly apply without checking the proposed changes.

## Acceptance and shutdown

After successful apply, inspect the deployment status, application URL, EKS/Jenkins/bootstrap identifiers and AWS console links using Terraform outputs. The output is not a continuous health check. Verify the exact SSM association executions and every item in [validation](validation.md).

Follow the [safe destruction](safe-destruction.md) procedure when testing ends. Export required logs before approving deletion. Verify residual resources and charges in the AWS console. Preserve state until cleanup is confirmed.

Close the dedicated PowerShell process when finished, or clear the temporary credential and configuration environment variables:

```powershell
Remove-Item Env:AWS_ACCESS_KEY_ID,Env:AWS_SECRET_ACCESS_KEY,Env:AWS_SESSION_TOKEN,Env:AWS_SECURITY_TOKEN,Env:AWS_CONFIG_FILE,Env:AWS_SHARED_CREDENTIALS_FILE,Env:AWS_EC2_METADATA_DISABLED,Env:AWS_REGION,Env:AWS_DEFAULT_REGION,Env:TF_VAR_expected_account_id -ErrorAction SilentlyContinue
```

Clearing local variables does not revoke AWS keys. Revoke or rotate disposable credentials through authorized account administration when no longer needed.
