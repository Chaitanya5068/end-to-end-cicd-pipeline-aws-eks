[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PlanPath,
    [switch]$DeleteArchive,
    [switch]$Recovery,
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
$prepared = [string]$current.destroy_prepared.value
if ($id -notmatch '^[a-f0-9]{12}$' -or [string]::IsNullOrWhiteSpace($prepared)) {
    throw 'Deployment identity or successful preparation output missing.'
}
if ($current.deployment_status.value -ne 'DESTROY_PREPARATION_REQUESTED' -or
    $prior.deployment_id.value -ne $id -or
    $prior.destroy_prepared.value -ne $prepared) {
    throw 'Saved plan does not match prepared deployment state.'
}
$expectedAccountId = [string]$current.expected_account_id.value
$planAccount = $plan.variables.expected_account_id.value
if ($expectedAccountId -notmatch '^[0-9]{12}$' -or
    $prior.expected_account_id.value -ne $expectedAccountId -or
    ($null -ne $planAccount -and $planAccount -ne $expectedAccountId)) {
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
if ($archive.Count -eq 0 -and $Recovery) {
    if ($DeleteArchive.IsPresent) {
        throw 'Archive already absent from plan state; recovery must omit DeleteArchive.'
    }
} else {
    if ($archive.Count -ne 1 -or
        $archive[0].values.bucket -ne $current.logs_bucket_name.value -or
        $prior.logs_bucket_name.value -ne $current.logs_bucket_name.value) {
        throw 'Project archive identity mismatch.'
    }
    if ($archive[0].values.force_destroy -isnot [bool] -or
        $archive[0].values.force_destroy -ne $DeleteArchive.IsPresent) {
        throw 'Archive force_destroy in prior state must match explicit approval.'
    }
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
if ($Recovery) {
    Write-Host 'Recovery mode: inspect previous successful preparation evidence and the failed destruction.'
    Write-Host 'Verify no resumed builds, load balancers, volumes or surviving unprepared workloads.'
    Write-Host 'Remaining managed addresses (state only, not an AWS inventory):'
    $expected | Sort-Object | ForEach-Object { Write-Host $_ }
} else {
    Write-Host "Review the exact SSM preparation association in the AWS console: $prepared"
    Write-Host 'Verify current Success, no resumed builds, and no remaining load balancers or volumes.'
}
if ((Read-Host 'Enter VERIFIED only after checking the AWS console') -cne 'VERIFIED') {
    throw 'Cleanup not verified.'
}
$approval = if ($Recovery) { "RECOVER-$id" } else { "DESTROY-$id" }
if ((Read-Host "Type $approval to approve this saved plan") -cne $approval) {
    throw 'Destruction not approved.'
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
    # A nonempty managed vault must not cause a late partial destroy.
    $backupPlan = @($managed | Where-Object { $_.address -ceq 'module.disaster_recovery[0].aws_backup_plan.daily' })
    $ownedVault = @($managed | Where-Object { $_.address -ceq 'module.disaster_recovery[0].aws_backup_vault.recovery[0]' })
    $ownedRole = @($managed | Where-Object { $_.address -ceq 'module.disaster_recovery[0].aws_iam_role.backup[0]' })
    if ($backupPlan.Count -eq 0 -and ($ownedVault.Count -gt 0 -or $ownedRole.Count -gt 0)) {
        # Partial teardown can remove the plan before the protected vault.
        # Never skip the remaining vault/role safety check merely because plan is gone.
        $vault = [string]$current.recovery_backup_vault.value
        $volume = [string]$current.recovery_volume_arn.value
        if (-not $Recovery -or $vault -cne "devops-$id-recovery" -or -not $volume) {
            throw 'Remaining recovery resources require explicit recovery mode and verified identity.'
        }
        if ($ownedVault.Count -eq 1 -and ($ownedVault[0].values.name -cne $vault -or $ownedVault[0].values.force_destroy -ne $false)) {
            throw 'Backup vault identity or protection mismatch.'
        }
        python (Join-Path $root 'scripts/recovery.py') --region $region --account $expectedAccountId --deployment $id check-teardown --vault $vault --volume $volume --owned --plan-absent
        if ($LASTEXITCODE -ne 0) { throw 'Remaining recovery vault check failed; preserve recovery points and resolve before destruction.' }
    }
    if ($backupPlan.Count -gt 0) {
        if ($backupPlan.Count -ne 1 -or @($managed | Where-Object { $_.address -ceq 'module.disaster_recovery[0].aws_backup_selection.jenkins[0]' }).Count -ne 0) {
            throw 'Backup selection must be removed in preparation.'
        }
        $vault = [string]$current.recovery_backup_vault.value
        $volume = [string]$current.recovery_volume_arn.value
        $backupPlanId = [string]$current.recovery_backup_plan_id.value
        if (-not $vault -or -not $volume -or -not $backupPlanId -or $backupPlan[0].values.id -cne $backupPlanId) {
            throw 'Backup recovery identity missing or mismatched.'
        }
        $owned = @($managed | Where-Object { $_.address -ceq 'module.disaster_recovery[0].aws_backup_vault.recovery[0]' })
        $backupArgs = @((Join-Path $root 'scripts/recovery.py'), '--region', $region, '--account', $expectedAccountId,
            '--deployment', $id, 'check-teardown', '--vault', $vault, '--volume', $volume, '--plan', $backupPlanId)
        if ($owned.Count -eq 1) {
            if ($owned[0].values.name -cne $vault -or $owned[0].values.force_destroy -ne $false) { throw 'Backup vault identity or protection mismatch.' }
            $backupArgs += '--owned'
        }
        python @backupArgs
        if ($LASTEXITCODE -ne 0) { throw 'Backup teardown check failed; preserve recovery points and resolve before destruction.' }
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
    $env:AWS_ACCESS_KEY_ID = $oldAwsAccess
    $env:AWS_SECRET_ACCESS_KEY = $oldAwsSecret
}
Write-Host 'Terraform apply completed. Verify residual resources and charges in the AWS console.'
