[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PlanPath,
    [switch]$DeleteArchive,
    [switch]$RetryPreparation,
    [switch]$UseRuntimeCredentials
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if ((Get-Location).Path -ne $root) {
    throw 'Run from the deployed repository root with its original state.'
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
if ($id -notmatch '^[a-f0-9]{12}$') {
    throw 'Deployment identity missing.'
}
if ($prior.deployment_id.value -ne $id) {
    throw 'Saved plan does not match deployment state.'
}
$expectedAccountId = [string]$current.expected_account_id.value
$planAccount = $plan.variables.expected_account_id.value
if ($expectedAccountId -notmatch '^[0-9]{12}$' -or
    $prior.expected_account_id.value -ne $expectedAccountId -or
    ($null -ne $planAccount -and $planAccount -ne $expectedAccountId)) {
    throw 'Account mismatch.'
}
if ($plan.variables.prepare_destroy.value -ne $true -or $plan.variables.enable_infrastructure.value -ne $true) {
    throw 'Plan must be created with prepare_destroy=true.'
}
if ([bool]$plan.variables.delete_log_archive.value -ne $DeleteArchive.IsPresent) {
    throw 'Archive deletion flag does not match the reviewed plan.'
}
# Verify the saved preparation plan using only the original managed state.
$rawState = terraform show -json
if ($LASTEXITCODE -ne 0) { throw 'Cannot read current Terraform state.' }
$state = ($rawState -join "`n") | ConvertFrom-Json
function Get-ManagedResources($Module) {
    if ($null -eq $Module) { return }
    foreach ($resource in @($Module.resources)) {
        if ($resource.mode -eq 'managed') { $resource }
    }
    foreach ($child in @($Module.child_modules)) {
        if ($null -ne $child) { Get-ManagedResources $child }
    }
}
function Get-Addresses($Resources) {
    $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($resource in $Resources) {
        if ([string]::IsNullOrWhiteSpace($resource.address) -or -not $set.Add([string]$resource.address)) {
            throw 'Invalid or duplicate managed resource address.'
        }
    }
    return ,$set
}
$live = @(Get-ManagedResources $state.values.root_module)
$managed = @(Get-ManagedResources $plan.prior_state.values.root_module)
$expected = Get-Addresses $live
$priorAddresses = Get-Addresses $managed
if ($expected.Count -eq 0 -or -not $expected.SetEquals($priorAddresses)) {
    throw 'Partial or targeted preparation plan refused.'
}
$archive = @($managed | Where-Object { $_.address -ceq 'module.logging.aws_s3_bucket.logs' })
if ($archive.Count -ne 1 -or $archive[0].values.bucket -cne $current.logs_bucket_name.value -or
    $prior.logs_bucket_name.value -cne $current.logs_bucket_name.value) {
    throw 'Project archive identity mismatch.'
}
$create = @('aws_ssm_association.stop_jenkins[0]', 'aws_ssm_association.prepare_destroy[0]')
$delete = @('aws_ssm_association.eks_ready[0]', 'aws_ssm_association.monitoring_ready[0]',
    'aws_ssm_association.initial_build[0]', 'aws_ssm_association.application_ready[0]')
# The exact backup assignment may be removed to stop new scheduled jobs.
$backupSelection = 'module.disaster_recovery[0].aws_backup_selection.jenkins[0]'
if ($expected.Contains($backupSelection)) { $delete += $backupSelection }
$seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$remaining = Get-Addresses $live
foreach ($change in $plan.resource_changes) {
    if ($change.mode -ne 'managed') { continue }
    $address = [string]$change.address
    if (-not $seen.Add($address)) { throw 'Duplicate change address.' }
    $actions = @($change.change.actions)
    if ($actions.Count -ne 1) {
        # Only a tainted cleanup association may be recreated on explicit retry.
        if (-not $RetryPreparation -or $address -cnotin $create -or
            -not $expected.Contains($address) -or ($actions -join ',') -cne 'delete,create' -or
            $change.action_reason -cne 'replace_because_tainted') {
            throw "Replacement or unsupported action refused: $address"
        }
        $before = $change.change.before
        $after = $change.change.after
        if ($null -eq $before -or $null -eq $after) { throw 'Cleanup retry identity missing.' }
        foreach ($name in @('name','association_name','targets','parameters','region','tags','wait_for_success_timeout_seconds')) {
            if ($null -eq $before.$name -or $null -eq $after.$name -or
                ($before.$name | ConvertTo-Json -Depth 100 -Compress) -cne ($after.$name | ConvertTo-Json -Depth 100 -Compress) -or
                ($change.change.after_unknown.$name | ConvertTo-Json -Depth 100 -Compress | Select-String -Pattern '\btrue\b')) {
                throw "Cleanup retry configuration mismatch: $name"
            }
        }
        # Compare every remaining known input, ignoring only provider-generated IDs.
        $names = @($before.PSObject.Properties.Name) + @($after.PSObject.Properties.Name)
        foreach ($name in ($names | Sort-Object -Unique)) {
            if ($name -cin @('id','association_id','tags_all')) { continue }
            if (($before.$name | ConvertTo-Json -Depth 100 -Compress) -cne ($after.$name | ConvertTo-Json -Depth 100 -Compress) -or
                ($change.change.after_unknown.$name | ConvertTo-Json -Depth 100 -Compress | Select-String -Pattern '\btrue\b')) {
                throw "Cleanup retry configuration mismatch: $name"
            }
        }
        continue
    }
    switch -CaseSensitive ($actions[0]) {
        'no-op' {
            if (-not $expected.Contains($address)) { throw "Unexpected retained resource: $address" }
        }
        'create' {
            if ($address -cnotin $create -or $expected.Contains($address)) { throw "Unexpected creation: $address" }
            [void]$remaining.Add($address)
        }
        'delete' {
            if ($address -cnotin $delete -or -not $expected.Contains($address)) { throw "Unexpected deletion: $address" }
            [void]$remaining.Remove($address)
        }
        'update' {
            if ($address -cne 'module.logging.aws_s3_bucket.logs' -or -not $expected.Contains($address)) {
                throw "Unexpected update: $address"
            }
            $before = $change.change.before
            $after = $change.change.after
            if ($null -eq $before -or $null -eq $after -or
                $before.bucket -cne $current.logs_bucket_name.value -or
                $after.bucket -cne $before.bucket -or
                $after.force_destroy -isnot [bool] -or $after.force_destroy -ne $DeleteArchive.IsPresent) {
                throw 'Archive update does not match explicit approval.'
            }
            foreach ($property in @($change.change.after_unknown.PSObject.Properties)) {
                if ($property.Value | ConvertTo-Json -Depth 100 -Compress | Select-String -Pattern '\btrue\b') {
                    throw 'Unknown archive update values refused.'
                }
            }
            $names = @($before.PSObject.Properties.Name) + @($after.PSObject.Properties.Name)
            foreach ($name in ($names | Sort-Object -Unique)) {
                if ($name -ceq 'force_destroy') { continue }
                if (($before.$name | ConvertTo-Json -Depth 100 -Compress) -cne
                    ($after.$name | ConvertTo-Json -Depth 100 -Compress)) {
                    throw "Unexpected archive attribute change: $name"
                }
            }
        }
        default { throw "Unsupported action: $address" }
    }
}
foreach ($address in $create) {
    if (-not $remaining.Contains($address)) { throw "Missing cleanup association: $address" }
}
foreach ($address in $delete) {
    if ($remaining.Contains($address)) { throw "Readiness association still present: $address" }
}
$planned = @(Get-ManagedResources $plan.planned_values.root_module)
$plannedAddresses = Get-Addresses $planned
if (-not $remaining.SetEquals($plannedAddresses)) { throw 'Planned resources do not match allowed preparation changes.' }
$plannedArchive = @($planned | Where-Object { $_.address -ceq 'module.logging.aws_s3_bucket.logs' })
if ($plannedArchive.Count -ne 1 -or $plannedArchive[0].values.force_destroy -isnot [bool] -or
    $plannedArchive[0].values.force_destroy -ne $DeleteArchive.IsPresent) { throw 'Planned archive flag mismatch.' }
if ($RetryPreparation) {
    Write-Host 'Retry mode: inspect the failed SSM output first; only identical tainted cleanup associations can be replaced.'
}
Write-Host 'Preparation plan contains only allowed cleanup changes.'
if ((Read-Host "Type PREPARE-$id to authorize disruptive cleanup") -cne "PREPARE-$id") {
    throw 'Preparation not approved.'
}
if ((Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash -ne $planHash) {
    throw 'Saved plan changed after review.'
}
# Saved plans omit ephemeral credentials. Supply them again without placing
# secrets on the command line, and restore the process environment on exit.
$oldAccess = $env:TF_VAR_aws_access_key
$oldSecret = $env:TF_VAR_aws_secret_key
$oldAwsAccess = $env:AWS_ACCESS_KEY_ID
$oldAwsSecret = $env:AWS_SECRET_ACCESS_KEY
if ($env:AWS_SESSION_TOKEN -or $env:AWS_SECURITY_TOKEN) {
    throw 'Clear stale AWS session tokens before using IAM user credentials.'
}
if ($env:AWS_ENDPOINT_URL -or $env:AWS_ENDPOINT_URL_STS) {
    throw 'Clear custom AWS endpoint overrides before account verification.'
}
try {
    if (-not $UseRuntimeCredentials) {
        $env:TF_VAR_aws_access_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS access key ID' -AsSecureString)).Password
        $env:TF_VAR_aws_secret_key = [System.Net.NetworkCredential]::new('', (Read-Host 'AWS secret access key' -AsSecureString)).Password
    }
    if ([string]::IsNullOrWhiteSpace($env:TF_VAR_aws_access_key) -or [string]::IsNullOrWhiteSpace($env:TF_VAR_aws_secret_key)) {
        throw 'Both runtime credentials are required.'
    }
    if ((Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash -ne $planHash) {
        throw 'Saved plan changed after review.'
    }
    $env:AWS_ACCESS_KEY_ID = $env:TF_VAR_aws_access_key
    $env:AWS_SECRET_ACCESS_KEY = $env:TF_VAR_aws_secret_key
    $region = [string]$plan.variables.aws_region.value
    if ($region -notmatch '^[a-z]{2}-[a-z]+-[0-9]+$') { throw 'Saved plan region is invalid.' }
    $account = python (Join-Path $root 'scripts/aws-sdk.py') --region $region identity Account
    if ($LASTEXITCODE -ne 0 -or ([string]$account).Trim() -cne $expectedAccountId) {
        throw 'Authenticated account mismatch.'
    }
    if ((Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash -ne $planHash) {
        throw 'Saved plan changed after review.'
    }
    terraform apply -input=false $resolved
    if ($LASTEXITCODE -ne 0) {
        throw 'Terraform preparation failed; preserve state and inspect SSM associations.'
    }
} finally {
    $env:TF_VAR_aws_access_key = $oldAccess
    $env:TF_VAR_aws_secret_key = $oldSecret
    $env:AWS_ACCESS_KEY_ID = $oldAwsAccess
    $env:AWS_SECRET_ACCESS_KEY = $oldAwsSecret
}
Write-Host 'Preparation apply completed. Verify cleanup association success in the AWS console before final destruction.'
