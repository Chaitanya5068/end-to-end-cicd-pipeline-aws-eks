[CmdletBinding()]
param([Parameter(Mandatory)][string]$TerraformExe)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if ((Get-Location).Path -ne $root) { throw 'Run from the original deployed repository root.' }
if (Get-ChildItem Env: | Where-Object { $_.Name -match '^TF_CLI_ARGS($|_)|^TF_LOG|^AWS_ENDPOINT_URL|^AWS_(SESSION|SECURITY)_TOKEN$' }) {
    throw 'Clear injected CLI arguments, logging, custom endpoints and stale session tokens.'
}
if (Get-ChildItem -LiteralPath $root -File -Force | Where-Object {
    $_.Name -in @('terraform.tfvars','terraform.tfvars.json','override.tf','override.tf.json') -or
    $_.Name -match '\.auto\.tfvars(\.json)?$|_override\.tf(\.json)?$'
}) { throw 'Automatic variable or override files refused. Restore original noncredential inputs using TF_VAR environment variables.' }
$raw = & $TerraformExe output -json
if ($LASTEXITCODE -ne 0) { throw 'Cannot read original deployment outputs.' }
$current = ($raw -join [Environment]::NewLine) | ConvertFrom-Json
$account = [string]$current.expected_account_id.value
$id = [string]$current.deployment_id.value
$arn = [string]$current.eks_cluster_arn.value
if ($account -notmatch '^[0-9]{12}$' -or $id -notmatch '^[a-f0-9]{12}$' -or
    $arn -notmatch ('^arn:aws:eks:([a-z]{2}-[a-z]+-[0-9]+):' + $account + ':cluster/devops-' + $id + '-eks$')) {
    throw 'Original deployment identity missing. Use the documented recovery procedure.'
}
$originalRegion = $Matches[1]
$names = @('TF_VAR_aws_access_key','TF_VAR_aws_secret_key','TF_VAR_aws_region',
    'TF_VAR_expected_account_id','TF_VAR_enable_infrastructure','TF_VAR_prepare_destroy',
    'TF_VAR_delete_log_archive','AWS_ACCESS_KEY_ID','AWS_SECRET_ACCESS_KEY')
$previous = @{}
foreach ($name in $names) { $previous[$name] = [Environment]::GetEnvironmentVariable($name,'Process') }
$temp = $null
try {
    Write-Host '================================================'
    Write-Host '       DEVOPS PLATFORM - SAFE DESTRUCTION'
    Write-Host '================================================'
    $region = Read-Host 'AWS Region [us-east-1]'
    if ([string]::IsNullOrWhiteSpace($region)) { $region = 'us-east-1' }
    if ($region -cne $originalRegion) { throw 'Region does not match original EKS deployment.' }
    $env:TF_VAR_aws_region = $region
    $env:TF_VAR_aws_access_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS Access Key ID' -AsSecureString)).Password
    $env:TF_VAR_aws_secret_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS Secret Access Key' -AsSecureString)).Password
    if ([string]::IsNullOrWhiteSpace($env:TF_VAR_aws_access_key) -or [string]::IsNullOrWhiteSpace($env:TF_VAR_aws_secret_key)) { throw 'Both credentials required.' }
    $env:AWS_ACCESS_KEY_ID = $env:TF_VAR_aws_access_key
    $env:AWS_SECRET_ACCESS_KEY = $env:TF_VAR_aws_secret_key
    $actual = & python (Join-Path $root 'scripts/aws-sdk.py') --region $region identity Account
    if ($LASTEXITCODE -ne 0 -or ([string]$actual).Trim() -cne $account) { throw 'AWS account mismatch.' }
    Write-Host '[PASS] AWS credentials, account and deployment region verified'
    $env:TF_VAR_expected_account_id = $account
    $env:TF_VAR_enable_infrastructure = 'true'
    $env:TF_VAR_prepare_destroy = 'true'
    Write-Host 'Export required logs and release archives before proceeding. External backups must remain protected.'
    if ((Read-Host 'Type DELETE-ARCHIVE to authorize deletion of the workload log bucket') -cne 'DELETE-ARCHIVE') {
        throw 'Archive deletion not approved. Use the manual retention procedure instead.'
    }
    $env:TF_VAR_delete_log_archive = 'true'
    $temp = Join-Path ([System.IO.Path]::GetTempPath()) ('devops-destroy-' + [guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $temp)
    $prepare = Join-Path $temp 'prepare.tfplan'
    $destroy = Join-Path $temp 'destroy.tfplan'
    & $TerraformExe plan -input=false "-out=$prepare"
    if ($LASTEXITCODE -ne 0) { throw 'Preparation planning failed.' }
    & (Join-Path $root 'scripts/confirm-prepare-destroy.ps1') -PlanPath $prepare -DeleteArchive -UseRuntimeCredentials
    & $TerraformExe plan -destroy -input=false "-out=$destroy"
    if ($LASTEXITCODE -ne 0) { throw 'Destruction planning failed.' }
    & (Join-Path $root 'scripts/confirm-destroy.ps1') -PlanPath $destroy -DeleteArchive -UseRuntimeCredentials
    $remaining = @(& $TerraformExe state list)
    if ($LASTEXITCODE -ne 0 -or $remaining.Count -ne 0) { throw 'State verification failed or managed resources remain.' }
    Write-Host '[PASS] No managed resources remain in Terraform state'
    Write-Host '[REQUIRED] Verify residual AWS resources, retained backups and charges in the console.'
} finally {
    foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name,$previous[$name],'Process') }
    if ($temp -and (Test-Path -LiteralPath $temp)) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
