[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/confirm-destroy.ps1'
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path (Join-Path $temp 'scripts') -Force | Out-Null
Copy-Item $source (Join-Path $temp 'scripts/confirm-destroy.ps1')

# Run each scenario in a fresh PowerShell process. All Terraform calls and
# interactive confirmations are intercepted in that process; no AWS calls.
$wrapper = @'
param([switch]$DeleteArchive, [switch]$Recovery)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
Remove-Item Env:AWS_SESSION_TOKEN,Env:AWS_SECURITY_TOKEN,Env:AWS_ENDPOINT_URL,Env:AWS_ENDPOINT_URL_STS -ErrorAction SilentlyContinue
$env:AWS_ACCESS_KEY_ID = 'prior-access'
$env:AWS_SECRET_ACCESS_KEY = 'prior-secret'
Remove-Item Env:TF_VAR_aws_access_key,Env:TF_VAR_aws_secret_key -ErrorAction SilentlyContinue
$global:DevOpsFixture = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'fixture.json') -Raw | ConvertFrom-Json
$global:DevOpsPrompts = 0
$global:DevOpsTestRoot = $PSScriptRoot
function global:terraform {
    $global:LASTEXITCODE = 0
    switch ($args[0]) {
        'output' { $global:DevOpsFixture.current | ConvertTo-Json -Depth 30 -Compress }
        'show' {
            if ($args.Count -eq 2 -and $args[1] -eq '-json') {
                $global:DevOpsFixture.state | ConvertTo-Json -Depth 30 -Compress
            } elseif ($args.Count -eq 3 -and $args[1] -eq '-json') {
                $global:DevOpsFixture.plan | ConvertTo-Json -Depth 30 -Compress
            } else { throw 'Unexpected show arguments' }
        }
        'apply' {
            if ($args.Count -ne 3 -or $args[1] -ne '-input=false' -or
                $env:TF_VAR_aws_access_key -ne 'fixture-access' -or $env:TF_VAR_aws_secret_key -ne 'fixture-secret') {
                throw 'Mock apply did not receive ephemeral credentials through environment.'
            }
            Set-Content -LiteralPath (Join-Path $global:DevOpsTestRoot 'applied') -Value 'mock only'
        }
        default { throw "Unexpected Terraform mock command: $($args[0])" }
    }
}
function global:python {
    if ((Split-Path $args[0] -Leaf) -ne 'aws-sdk.py' -or $args[1] -ne '--region' -or $args[2] -ne 'us-east-1' -or $args[3] -ne 'identity' -or $args[4] -ne 'Account' -or
        $env:AWS_ACCESS_KEY_ID -ne 'fixture-access' -or $env:AWS_SECRET_ACCESS_KEY -ne 'fixture-secret') {
        throw 'Unexpected AWS identity request.'
    }
    $global:LASTEXITCODE = 0
    $global:DevOpsFixture.authenticated_account
}
function global:Read-Host {
    param([string]$Prompt, [switch]$AsSecureString)
    if ($AsSecureString) {
        if ($Prompt -eq 'AWS access key ID') { return (ConvertTo-SecureString 'fixture-access' -AsPlainText -Force) }
        if ($Prompt -eq 'AWS secret access key') { return (ConvertTo-SecureString 'fixture-secret' -AsPlainText -Force) }
        throw 'Unexpected secure prompt'
    }
    $global:DevOpsPrompts++
    if ($global:DevOpsPrompts -eq 1) { return 'VERIFIED' }
    if ($global:DevOpsFixture.tamper) {
        Set-Content -LiteralPath (Join-Path $global:DevOpsTestRoot 'destroy.tfplan') -Value 'modified'
    }
    if ($Recovery) { return 'RECOVER-abcdef123456' }
    return 'DESTROY-abcdef123456'
}
try {
    & (Join-Path $PSScriptRoot 'scripts/confirm-destroy.ps1') -PlanPath (Join-Path $PSScriptRoot 'destroy.tfplan') -DeleteArchive:$DeleteArchive -Recovery:$Recovery
    if ($env:TF_VAR_aws_access_key -or $env:TF_VAR_aws_secret_key) { throw 'Runtime credential cleanup failed' }
    if ($env:AWS_ACCESS_KEY_ID -ne 'prior-access' -or $env:AWS_SECRET_ACCESS_KEY -ne 'prior-secret') { throw 'AWS credential restoration failed' }
    Write-Output "GUARD_ACCEPTED prompts=$global:DevOpsPrompts"
    exit 0
} catch {
    Write-Output "GUARD_REJECTED: $($_.Exception.Message)"
    exit 23
}
'@
Set-Content -LiteralPath (Join-Path $temp 'run-fixture.ps1') -Value $wrapper

function New-Fixture {
    $account = '0' * 12
    $current = @{
        deployment_id = @{value='abcdef123456'}
        destroy_prepared = @{value='association-fixture'}
        deployment_status = @{value='DESTROY_PREPARATION_REQUESTED'}
        expected_account_id = @{value=$account}
        logs_bucket_name = @{value='fixture-project-logs'}
    }
    $fixture = @{
        current = $current
        tamper = $false
        authenticated_account = $account
        plan = @{
            applyable=$true; complete=$true; errored=$false
            variables=@{expected_account_id=@{value=$null};aws_region=@{value='us-east-1'};prepare_destroy=@{value=$true};delete_log_archive=@{value=$true}}
            prior_state=@{values=@{outputs=$current;root_module=@{
                resources=@(@{address='random_id.deployment';mode='managed';values=@{}})
                child_modules=@(@{resources=@(@{address='module.logging.aws_s3_bucket.logs';mode='managed';values=@{bucket='fixture-project-logs';force_destroy=$true}})})
            }}}
            resource_changes=@(
                @{address='random_id.deployment';mode='managed';change=@{actions=@('delete')}}
                @{address='module.logging.aws_s3_bucket.logs';mode='managed';change=@{actions=@('delete')}}
            )
        }
    }
    # Separate deep copy: changing the plan cannot mutate the current-state fixture.
    $fixture.state = @{values=($fixture.plan.prior_state.values | ConvertTo-Json -Depth 30 | ConvertFrom-Json)}
    return $fixture
}

function Invoke-Fixture {
    param([string]$Name, [hashtable]$Fixture, [string]$ExpectedError, [switch]$NoArchive, [switch]$Recovery)
    $Fixture | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $temp 'fixture.json')
    Set-Content -LiteralPath (Join-Path $temp 'destroy.tfplan') -Value 'mock plan'
    $appliedPath = Join-Path $temp 'applied'
    Remove-Item -LiteralPath $appliedPath -ErrorAction SilentlyContinue
    $arguments = @('-NoProfile', '-NonInteractive', '-File', (Join-Path $temp 'run-fixture.ps1'))
    if (-not $NoArchive) { $arguments += '-DeleteArchive' }
    if ($Recovery) { $arguments += '-Recovery' }
    $output = & pwsh @arguments
    $code = $LASTEXITCODE
    $message = $output -join "`n"
    $applied = Test-Path -LiteralPath $appliedPath
    if ($ExpectedError) {
        if ($code -ne 23 -or $applied -or $message -notmatch ('GUARD_REJECTED: ' + $ExpectedError)) {
            throw "Unexpected result for ${Name} (exit=$code, applied=$applied): $message"
        }
    } elseif ($code -ne 0 -or -not $applied -or $message -notmatch 'GUARD_ACCEPTED prompts=2') {
        throw "Approved plan was not applied in mock (exit=$code): $message"
    }
    Write-Host "PASS: $Name"
}

try {
    $fixture = New-Fixture
    $fixture.plan.resource_changes = @($fixture.plan.resource_changes[0])
    Invoke-Fixture 'targeted plan' $fixture 'Partial or targeted'
    $fixture = New-Fixture
    $fixture.plan.complete = $false
    Invoke-Fixture 'incomplete plan' $fixture 'Saved plan is incomplete'
    $fixture = New-Fixture
    $fixture.plan.prior_state.values.root_module.resources = @()
    $fixture.plan.resource_changes = @($fixture.plan.resource_changes[1])
    Invoke-Fixture 'targeted prior state' $fixture 'Partial or targeted'
    $fixture = New-Fixture
    $fixture.plan.variables.expected_account_id.value = '1' * 12
    Invoke-Fixture 'wrong account' $fixture 'Account mismatch'
    $fixture = New-Fixture
    $fixture.authenticated_account = '1' * 12
    Invoke-Fixture 'wrong authenticated account' $fixture 'Authenticated account mismatch'
    $fixture = New-Fixture
    $fixture.plan.variables.delete_log_archive.value = $false
    Invoke-Fixture 'archive state disagrees with approval' $fixture 'Archive force_destroy' -NoArchive
    $fixture = New-Fixture
    $fixture.plan.prior_state.values.root_module.child_modules[0].resources[0].values.bucket = 'unrelated-bucket'
    Invoke-Fixture 'wrong archive' $fixture 'Project archive identity mismatch'
    $fixture = New-Fixture
    $fixture.plan.resource_changes[0].change.actions = @('delete','create')
    Invoke-Fixture 'replacement' $fixture 'Expected a destroy-only plan'
    $fixture = New-Fixture
    $fixture.tamper = $true
    Invoke-Fixture 'modified saved plan' $fixture 'Saved plan changed after review'
    Invoke-Fixture 'approved full destruction (mock only)' (New-Fixture)
    $fixture = New-Fixture
    $fixture.plan.prior_state.values.root_module.child_modules = @()
    $fixture.state.values.root_module.child_modules = @()
    $fixture.plan.resource_changes = @($fixture.plan.resource_changes[0])
    $fixture.plan.variables.delete_log_archive.value = $false
    Invoke-Fixture 'archive absent without recovery' $fixture 'Project archive identity mismatch' -NoArchive
    Invoke-Fixture 'remaining resources after archive deletion' $fixture -NoArchive -Recovery
    $fixture.plan.variables.delete_log_archive.value = $true
    Invoke-Fixture 'absent archive approval refused' $fixture 'Archive already absent' -Recovery
    $fixture = New-Fixture
    $fixture.plan.resource_changes[0].change.actions = @('create')
    Invoke-Fixture 'recovery refuses recreation' $fixture 'Expected a destroy-only plan' -Recovery
    $fixture = New-Fixture
    $fixture.current.destroy_prepared.value = ''
    Invoke-Fixture 'recovery refuses missing preparation evidence' $fixture 'Deployment identity or successful preparation output missing' -Recovery
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}
