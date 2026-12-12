# Automated root deployment runbook

**Controlled integration test:** Review CI, account, costs and the actual plan before authorizing apply. The project operator has reported completion of all nine portfolio acceptance phases; see [validation](validation.md). For future deployments, review the exact revision and collect acceptance evidence appropriate to the changes.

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
| aws_access_key | Required, sensitive, ephemeral IAM user access key ID |
| aws_secret_key | Required, sensitive, ephemeral IAM user secret access key |
| expected_account_id | Optional independent account restriction (null by default); use for saved-plan deployment |
| aws_region | Required; enter us-east-1 for the first integration test |
| enable_infrastructure | Required; enter true only for an authorized integration test |
| repository_branch | main (override only with the intended reviewed branch) |
| eks_cluster_version | 1.36 |
| require_free_tier_eligible | true |
| jenkins_candidates | m7i-flex.large, t3.large |
| worker_candidates | c7i-flex.large, t3.medium |
| log_retention_days | 30 |
| enable_firehose | false; enable only with confirmed account support |
| additional_update_vcpus | 0; review replacement surge capacity |
| platform_ami_revision | 0; image refresh requires reviewed replacement |
| prepare_destroy | false for deployment |
| delete_log_archive | false for deployment |

Do not use root credentials. Credentials are required root input variables marked sensitive and ephemeral, referenced only by the AWS provider. Terraform omits these values from saved plans and state. Native CLI prompts may echo input; use a private terminal without screen sharing, transcripts or debug logging. Never supply real keys via command-line -var arguments, Git, .tfvars files or chat.

## Fresh masked prompts (recommended on Windows)

From the repository root, after `terraform init`, run `& .\scripts\deploy.ps1 -Action plan` to preview or `& .\scripts\deploy.ps1` to apply. This optional wrapper always collects the region and both IAM user keys again, masks key input, refuses automatic root variable/override files and injected CLI flags, and restores its modified environment variables on exit. It does not use AWS CLI. Terraform still reviews the plan and requires the usual approval for apply. It supports the existing dedicated IAM user model, not temporary assumed-role credentials. Do not use transcripts or debug logging. Plain Terraform commands remain supported, but preassigned input variables suppress native prompts.

## Simple interactive deployment

From the reviewed repository root, run:

```powershell
terraform init -lockfile=readonly
terraform validate
terraform plan
```

Enter us-east-1 for aws_region, the IAM access key ID, secret access key and true for enable_infrastructure when prompted. Terraform discovers the account automatically; check the expected_account_id output in the plan before approval. No independent account restriction is active unless the optional variable is set. Existing state is checked against the original account. Required inputs are prompted when they have not already been supplied. Clear stale AWS session tokens or conflicting Terraform variable overrides if using long-lived IAM user keys.

Review the complete plan, selected instance types, quota, costs, resource changes and public exposure. The quota check credits matching running/pending instances belonging to the deployment (EC2 instance profiles and EKS cluster/node-group tags), capped at the desired count per role. All other active instances remain counted conservatively. Review replacements and EKS rolling updates separately: set additional_update_vcpus to the required temporary surge capacity before planning; the steady-state check cannot infer all replacement actions. Never bypass quota checks. Preserve the generated provider lock file with the reviewed checkout.

Only after review, run:

```powershell
terraform apply
```

Supply the requested inputs again, review the newly generated plan and type yes only if it is correct. A plain apply creates a new plan; it is not an application of the earlier preview.

## Optional saved-plan and masked credential input

For a precise reviewed saved plan, first identify the intended account from the interactive plan, then set the optional TF_VAR_expected_account_id to that verified 12-digit account before running terraform plan -out=deployment.tfplan. This pins the provider account for saved-plan apply even if ephemeral credentials change. Review with terraform show deployment.tfplan. Do not apply an unpinned saved deployment plan. Ephemeral credentials are not stored in the plan and must be supplied again at apply. Supply them using masked PowerShell prompts if native prompts are unsuitable:

```powershell
$env:TF_VAR_aws_access_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS access key ID' -AsSecureString)).Password
$env:TF_VAR_aws_secret_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS secret access key' -AsSecureString)).Password
```

With these environment variables set, Terraform uses them for both planning and applying. Run terraform apply deployment.tfplan only after explicit approval of the saved plan. Saved-plan mode does not ask for the usual yes confirmation. Treat the plan and state as sensitive even though the ephemeral credentials are excluded. Environment variables remain available to the current process and child processes; close the session or clear them after use. Use the guarded procedure for destruction, never a raw destroy.

An interrupted or failed apply can leave billable resources. Preserve state, inspect the AWS console and follow the [troubleshooting](troubleshooting.md) and [safe destruction](safe-destruction.md) guides. Do not re-clone, reset state or repeatedly apply without checking the proposed changes.

## Acceptance and shutdown

After successful apply, inspect the deployment status, application URL, EKS/Jenkins/bootstrap identifiers and AWS console links using Terraform outputs. The output is not a continuous health check. Verify the exact SSM association executions and every item in [validation](validation.md).

Follow the [safe destruction](safe-destruction.md) procedure when testing ends. Export required logs before approving deletion. Verify residual resources and charges in the AWS console. Preserve state until cleanup is confirmed.

Close the dedicated PowerShell process when finished, or clear the temporary credential and configuration environment variables:

```powershell
Remove-Item Env:TF_VAR_aws_access_key,Env:TF_VAR_aws_secret_key,Env:TF_VAR_expected_account_id,Env:TF_VAR_enable_infrastructure -ErrorAction SilentlyContinue
```

Clearing local variables does not revoke AWS keys. Revoke or rotate disposable credentials through authorized account administration when no longer needed.

## Terraform provider dependency locks

Commit the lock files for all three independent Terraform roots. CI initializes them in read-only mode. The automated root selects AWS 6.75.0 and Random 3.9.1; bootstrap and legacy dev retain AWS 6.74.0 to avoid unnecessary upgrades. All locks include Terraform-generated Linux AMD64 and Windows AMD64 checksums. Run `terraform init -lockfile=readonly` from the intended root before deployment. For an intentional provider upgrade, review constraints, run `terraform init -upgrade` and `terraform providers lock -platform=linux_amd64 -platform=windows_amd64` in that root, review the lock diff and validate through CI. Never commit state, plans, credentials or the .terraform directory. The lock file pins providers, not the Terraform executable or all external dependencies.

## Interactive notification inputs

Root deployment, preparation and destruction plans now require `enable_notifications` and `notification_email`. Enter `true` and a valid email, or `false` and `none`. Keep the original inputs for all plans against the deployment. Terraform handles prompts itself; credentials remain sensitive and ephemeral. Never share terminal transcripts containing credentials. Guarded saved-plan apply retains masked credential prompts.
