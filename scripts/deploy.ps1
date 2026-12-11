[CmdletBinding()]
param(
    [ValidateSet('plan', 'apply')][string]$Action = 'apply'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if ((Get-Location).Path -ne $root) {
    throw 'Run from the repository root.'
}
# Automatic variable files have higher precedence than TF_VAR inputs.
$overrides = @(Get-ChildItem -LiteralPath $root -File -Force | Where-Object {
    $_.Name -in @('terraform.tfvars', 'terraform.tfvars.json', 'override.tf', 'override.tf.json') -or
    $_.Name -match '\.auto\.tfvars(\.json)?$|_override\.tf(\.json)?$'
})
if ($overrides.Count -gt 0) {
    throw 'Move automatic variable and override files out of the root before using fresh interactive inputs.'
}
if (Get-ChildItem Env: | Where-Object { $_.Name -match '^TF_CLI_ARGS($|_)|^TF_LOG|^AWS_ENDPOINT_URL' }) {
    throw 'Clear injected Terraform CLI arguments, debug logging and AWS endpoint overrides first.'
}
$names = @('TF_VAR_aws_access_key', 'TF_VAR_aws_secret_key', 'TF_VAR_aws_region',
           'TF_VAR_enable_infrastructure', 'TF_VAR_prepare_destroy', 'TF_VAR_delete_log_archive',
           'AWS_SESSION_TOKEN', 'AWS_SECURITY_TOKEN')
$previous = @{}
foreach ($name in $names) {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
    foreach ($name in $names) {
        [Environment]::SetEnvironmentVariable($name, $null, 'Process')
    }
    $env:TF_VAR_aws_region = Read-Host 'AWS region'
    $env:TF_VAR_aws_access_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS access key ID' -AsSecureString)).Password
    $env:TF_VAR_aws_secret_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS secret access key' -AsSecureString)).Password
    if ($env:TF_VAR_aws_region -notmatch '^[a-z]{2}-[a-z]+-[0-9]+$' -or
        [string]::IsNullOrWhiteSpace($env:TF_VAR_aws_access_key) -or
        [string]::IsNullOrWhiteSpace($env:TF_VAR_aws_secret_key)) {
        throw 'Region and both runtime credentials are required.'
    }
    if ((Read-Host 'Authorize AWS infrastructure planning (type true)') -cne 'true') {
        throw 'Infrastructure authorization declined.'
    }
    $env:TF_VAR_enable_infrastructure = 'true'
    $env:TF_VAR_prepare_destroy = 'false'
    $env:TF_VAR_delete_log_archive = 'false'
    # Terraform provider authenticates directly; no AWS CLI is invoked.
    # Apply retains Terraform's normal plan review and yes confirmation.
    & terraform $Action '-input=true'
    if ($LASTEXITCODE -ne 0) { throw "Terraform $Action failed." }
} finally {
    foreach ($name in $names) {
        [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process')
    }
}
