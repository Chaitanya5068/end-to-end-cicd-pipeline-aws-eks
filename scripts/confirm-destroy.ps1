[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PlanPath,
    [switch]$DeleteArchive
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if ((Get-Location).Path -ne $root) {
    throw 'Run from the deployed repository root with its original state.'
}
$expectedAccountId = $env:TF_VAR_expected_account_id
if ([string]::IsNullOrWhiteSpace($expectedAccountId)) {
    $expectedAccountId = Read-Host 'Enter the original 12-digit AWS account ID'
}
if ($expectedAccountId -notmatch '^[0-9]{12}
$resolved = (Resolve-Path -LiteralPath $PlanPath).Path
if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
    throw 'Saved plan file required.'
}
# Keep plan and output JSON in memory; never print or commit them.
$raw = terraform output -json
if ($LASTEXITCODE -ne 0) { throw 'Cannot read deployed Terraform outputs.' }
$current = ($raw -join "`n") | ConvertFrom-Json
$planHash = (Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash
$raw = terraform show -json $resolved
if ($LASTEXITCODE -ne 0) { throw 'Cannot read saved Terraform plan.' }
$plan = ($raw -join "`n") | ConvertFrom-Json
if ($plan.errored -ne $false -or $plan.applyable -ne $true -or $plan.complete -ne $true) {
    throw 'Saved plan is incomplete, errored or not applicable.'
}
$prior = $plan.prior_state.values.outputs
$id = [string]$current.deployment_id.value
$prepared = [string]$current.destroy_prepared.value
if ($id -notmatch '^[a-f0-9]{12}$' -or [string]::IsNullOrWhiteSpace($prepared)) {
    throw 'Deployment identity or successful preparation output missing.'
}
if ($current.deployment_status.value -ne 'DESTROY_PREPARATION_REQUESTED' -or
    $prior.deployment_id.value -ne $id -or
    $prior.destroy_prepared.value -ne $prepared) {
    throw 'Saved plan does not match prepared deployment state.'
}
if ($current.expected_account_id.value -ne $expectedAccountId -or
    $prior.expected_account_id.value -ne $expectedAccountId -or
    $plan.variables.expected_account_id.value -ne $expectedAccountId) {
    throw 'Account mismatch.'
}
if ($plan.variables.prepare_destroy.value -ne $true) {
    throw 'Plan must be created with prepare_destroy=true.'
}
if ([bool]$plan.variables.delete_log_archive.value -ne $DeleteArchive.IsPresent) {
    throw 'Archive deletion flag does not match the reviewed plan.'
}
function Get-ManagedResources($Module) {
    if ($null -eq $Module) { return }
    foreach ($resource in @($Module.resources)) {
        if ($resource.mode -eq 'managed') { $resource }
    }
    foreach ($child in @($Module.child_modules)) {
        if ($null -ne $child) { Get-ManagedResources $child }
    }
}
$managed = @(Get-ManagedResources $plan.prior_state.values.root_module)
if ($managed.Count -eq 0) { throw 'Saved plan has no managed prior state.' }
$archive = @($managed | Where-Object { $_.address -eq 'module.logging.aws_s3_bucket.logs' })
if ($archive.Count -ne 1 -or
    $archive[0].values.bucket -ne $current.logs_bucket_name.value -or
    $prior.logs_bucket_name.value -ne $current.logs_bucket_name.value) {
    throw 'Project archive identity mismatch.'
}
if ($archive[0].values.force_destroy -isnot [bool] -or
    $archive[0].values.force_destroy -ne $DeleteArchive.IsPresent) {
    throw 'Archive force_destroy in prior state must match explicit approval.'
}
# Independently read the current state, not just the plan's prior state.
# A targeted plan can omit resources from its view of the deployment.
$rawState = terraform show -json
if ($LASTEXITCODE -ne 0) { throw 'Cannot read current Terraform state.' }
$state = ($rawState -join "`n") | ConvertFrom-Json
$liveResources = @(Get-ManagedResources $state.values.root_module)
if ($liveResources.Count -eq 0) { throw 'Current Terraform state has no managed resources.' }

$expected = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($resource in $liveResources) {
    if ([string]::IsNullOrWhiteSpace($resource.address) -or -not $expected.Add([string]$resource.address)) {
        throw 'Invalid or duplicate managed resource in current state.'
    }
}
$priorAddresses = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($resource in $managed) {
    if ([string]::IsNullOrWhiteSpace($resource.address) -or -not $priorAddresses.Add([string]$resource.address)) {
        throw 'Invalid or duplicate resource in plan prior state.'
    }
}
if (-not $expected.SetEquals($priorAddresses)) {
    throw 'Partial or targeted destruction plan refused: prior state does not match current state.'
}

$deleted = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($change in $plan.resource_changes) {
    if ($change.mode -ne 'managed') { continue }
    $actions = @($change.change.actions)
    if ($actions.Count -ne 1 -or $actions[0] -cne 'delete') {
        throw 'Expected a destroy-only plan; creation, replacement, update and retained resources are refused.'
    }
    if ([string]::IsNullOrWhiteSpace($change.address) -or -not $deleted.Add([string]$change.address)) {
        throw 'Invalid or duplicate destruction address.'
    }
}
if (-not $expected.SetEquals($deleted)) {
    throw 'Partial or targeted destruction plan refused: deletion addresses do not match current state.'
}
Write-Host "Review the exact SSM preparation association in the AWS console: $prepared"
Write-Host 'Verify current Success, no resumed builds, and no remaining load balancers or volumes.'
if ((Read-Host 'Enter VERIFIED only after checking the AWS console') -cne 'VERIFIED') {
    throw 'Cleanup not verified.'
}
if ((Read-Host "Type DESTROY-$id to approve this saved plan") -cne "DESTROY-$id") {
    throw 'Destruction not approved.'
}
if ((Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash -ne $planHash) {
    throw 'Saved plan changed after review.'
}
# Saved plans omit ephemeral credentials. Supply them again without placing
# secrets on the command line, and restore the process environment on exit.
$oldAccess = $env:TF_VAR_aws_access_key
$oldSecret = $env:TF_VAR_aws_secret_key
try {
    $env:TF_VAR_aws_access_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS access key ID' -AsSecureString)).Password
    $env:TF_VAR_aws_secret_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS secret access key' -AsSecureString)).Password
    if ([string]::IsNullOrWhiteSpace($env:TF_VAR_aws_access_key) -or [string]::IsNullOrWhiteSpace($env:TF_VAR_aws_secret_key)) {
        throw 'Both runtime credentials are required.'
    }
    if ((Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash -ne $planHash) {
        throw 'Saved plan changed after review.'
    }
    terraform apply -input=false $resolved
    if ($LASTEXITCODE -ne 0) {
        throw 'Terraform destruction failed; preserve state and inspect remaining resources.'
    }
} finally {
    $env:TF_VAR_aws_access_key = $oldAccess
    $env:TF_VAR_aws_secret_key = $oldSecret
}
Write-Host 'Terraform apply completed. Verify residual resources and charges in the AWS console.'
) {
    throw 'Supply the original 12-digit AWS account ID.'
}
$resolved = (Resolve-Path -LiteralPath $PlanPath).Path
if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
    throw 'Saved plan file required.'
}
# Keep plan and output JSON in memory; never print or commit them.
$raw = terraform output -json
if ($LASTEXITCODE -ne 0) { throw 'Cannot read deployed Terraform outputs.' }
$current = ($raw -join "`n") | ConvertFrom-Json
$planHash = (Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash
$raw = terraform show -json $resolved
if ($LASTEXITCODE -ne 0) { throw 'Cannot read saved Terraform plan.' }
$plan = ($raw -join "`n") | ConvertFrom-Json
if ($plan.errored -ne $false -or $plan.applyable -ne $true -or $plan.complete -ne $true) {
    throw 'Saved plan is incomplete, errored or not applicable.'
}
$prior = $plan.prior_state.values.outputs
$id = [string]$current.deployment_id.value
$prepared = [string]$current.destroy_prepared.value
if ($id -notmatch '^[a-f0-9]{12}$' -or [string]::IsNullOrWhiteSpace($prepared)) {
    throw 'Deployment identity or successful preparation output missing.'
}
if ($current.deployment_status.value -ne 'DESTROY_PREPARATION_REQUESTED' -or
    $prior.deployment_id.value -ne $id -or
    $prior.destroy_prepared.value -ne $prepared) {
    throw 'Saved plan does not match prepared deployment state.'
}
if ($current.expected_account_id.value -ne $expectedAccountId -or
    $prior.expected_account_id.value -ne $expectedAccountId -or
    $plan.variables.expected_account_id.value -ne $expectedAccountId) {
    throw 'Account mismatch.'
}
if ($plan.variables.prepare_destroy.value -ne $true) {
    throw 'Plan must be created with prepare_destroy=true.'
}
if ([bool]$plan.variables.delete_log_archive.value -ne $DeleteArchive.IsPresent) {
    throw 'Archive deletion flag does not match the reviewed plan.'
}
function Get-ManagedResources($Module) {
    if ($null -eq $Module) { return }
    foreach ($resource in @($Module.resources)) {
        if ($resource.mode -eq 'managed') { $resource }
    }
    foreach ($child in @($Module.child_modules)) {
        if ($null -ne $child) { Get-ManagedResources $child }
    }
}
$managed = @(Get-ManagedResources $plan.prior_state.values.root_module)
if ($managed.Count -eq 0) { throw 'Saved plan has no managed prior state.' }
$archive = @($managed | Where-Object { $_.address -eq 'module.logging.aws_s3_bucket.logs' })
if ($archive.Count -ne 1 -or
    $archive[0].values.bucket -ne $current.logs_bucket_name.value -or
    $prior.logs_bucket_name.value -ne $current.logs_bucket_name.value) {
    throw 'Project archive identity mismatch.'
}
if ($archive[0].values.force_destroy -isnot [bool] -or
    $archive[0].values.force_destroy -ne $DeleteArchive.IsPresent) {
    throw 'Archive force_destroy in prior state must match explicit approval.'
}
# Independently read the current state, not just the plan's prior state.
# A targeted plan can omit resources from its view of the deployment.
$rawState = terraform show -json
if ($LASTEXITCODE -ne 0) { throw 'Cannot read current Terraform state.' }
$state = ($rawState -join "`n") | ConvertFrom-Json
$liveResources = @(Get-ManagedResources $state.values.root_module)
if ($liveResources.Count -eq 0) { throw 'Current Terraform state has no managed resources.' }

$expected = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($resource in $liveResources) {
    if ([string]::IsNullOrWhiteSpace($resource.address) -or -not $expected.Add([string]$resource.address)) {
        throw 'Invalid or duplicate managed resource in current state.'
    }
}
$priorAddresses = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($resource in $managed) {
    if ([string]::IsNullOrWhiteSpace($resource.address) -or -not $priorAddresses.Add([string]$resource.address)) {
        throw 'Invalid or duplicate resource in plan prior state.'
    }
}
if (-not $expected.SetEquals($priorAddresses)) {
    throw 'Partial or targeted destruction plan refused: prior state does not match current state.'
}

$deleted = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($change in $plan.resource_changes) {
    if ($change.mode -ne 'managed') { continue }
    $actions = @($change.change.actions)
    if ($actions.Count -ne 1 -or $actions[0] -cne 'delete') {
        throw 'Expected a destroy-only plan; creation, replacement, update and retained resources are refused.'
    }
    if ([string]::IsNullOrWhiteSpace($change.address) -or -not $deleted.Add([string]$change.address)) {
        throw 'Invalid or duplicate destruction address.'
    }
}
if (-not $expected.SetEquals($deleted)) {
    throw 'Partial or targeted destruction plan refused: deletion addresses do not match current state.'
}
Write-Host "Review the exact SSM preparation association in the AWS console: $prepared"
Write-Host 'Verify current Success, no resumed builds, and no remaining load balancers or volumes.'
if ((Read-Host 'Enter VERIFIED only after checking the AWS console') -cne 'VERIFIED') {
    throw 'Cleanup not verified.'
}
if ((Read-Host "Type DESTROY-$id to approve this saved plan") -cne "DESTROY-$id") {
    throw 'Destruction not approved.'
}
if ((Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash -ne $planHash) {
    throw 'Saved plan changed after review.'
}
terraform apply $resolved
if ($LASTEXITCODE -ne 0) {
    throw 'Terraform destruction failed; preserve state and inspect remaining resources.'
}
Write-Host 'Terraform apply completed. Verify residual resources and charges in the AWS console.'
