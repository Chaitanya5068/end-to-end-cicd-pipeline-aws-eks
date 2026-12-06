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
if ($env:TF_VAR_expected_account_id -notmatch '^[0-9]{12}$') {
    throw 'Set the intended account in TF_VAR_expected_account_id.'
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
if ($plan.errored -eq $true -or $plan.applyable -eq $false -or $plan.complete -eq $false) {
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
if ($current.expected_account_id.value -ne $env:TF_VAR_expected_account_id -or
    $prior.expected_account_id.value -ne $env:TF_VAR_expected_account_id -or
    $plan.variables.expected_account_id.value -ne $env:TF_VAR_expected_account_id) {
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
$changes = @($plan.resource_changes | Where-Object { $_.mode -eq 'managed' })
$deletions = @($changes | Where-Object { $_.change.actions -contains 'delete' })
$unexpected = @($changes | Where-Object {
    @($_.change.actions | Where-Object { $_ -notin @('no-op', 'delete') }).Count -gt 0
})
if ($deletions.Count -eq 0 -or $unexpected.Count -gt 0) {
    throw 'Expected a destroy-only plan; creation, replacement and update are refused.'
}
$expected = @($managed.address | Sort-Object -Unique)
$actual = @($deletions.address | Sort-Object -Unique)
if ($expected.Count -ne $actual.Count -or
    @(Compare-Object -ReferenceObject $expected -DifferenceObject $actual).Count -gt 0) {
    throw 'Partial or targeted destruction plan refused.'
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
