[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/confirm-prepare-destroy.ps1'
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path (Join-Path $temp 'scripts') -Force | Out-Null
Copy-Item $source (Join-Path $temp 'scripts/confirm-prepare-destroy.ps1')

# Run each scenario in a fresh PowerShell process. All Terraform calls and
# interactive confirmations are intercepted in that process; no AWS calls.
$wrapper = @'
param([switch]$DeleteArchive, [switch]$RetryPreparation)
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
    if ($global:DevOpsFixture.tamper) {
        Set-Content -LiteralPath (Join-Path $global:DevOpsTestRoot 'destroy.tfplan') -Value 'modified'
    }
    return 'PREPARE-abcdef123456'
}
try {
    & (Join-Path $PSScriptRoot 'scripts/confirm-prepare-destroy.ps1') -PlanPath (Join-Path $PSScriptRoot 'destroy.tfplan') -DeleteArchive:$DeleteArchive -RetryPreparation:$RetryPreparation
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
        deployment_status = @{value='DEPLOYMENT_REQUESTED'}
        expected_account_id = @{value=$account}
        logs_bucket_name = @{value='fixture-project-logs'}
    }
    $jenkins = @{address='module.jenkins.aws_instance.jenkins';mode='managed';values=@{id='fixture-jenkins'}}
    $archive = @{address='module.logging.aws_s3_bucket.logs';mode='managed';values=@{bucket='fixture-project-logs';force_destroy=$false}}
    $ready = @{address='aws_ssm_association.initial_build[0]';mode='managed';values=@{}}
    $stop = @{address='aws_ssm_association.stop_jenkins[0]';mode='managed';values=@{}}
    $prepare = @{address='aws_ssm_association.prepare_destroy[0]';mode='managed';values=@{}}
    $archiveAfter = @{address=$archive.address;mode='managed';values=@{bucket='fixture-project-logs';force_destroy=$true}}
    $fixture = @{
        current=$current; tamper=$false; authenticated_account=$account
        plan=@{
            applyable=$true; complete=$true; errored=$false
            variables=@{expected_account_id=@{value=$null};aws_region=@{value='us-east-1'};enable_infrastructure=@{value=$true};prepare_destroy=@{value=$true};delete_log_archive=@{value=$true}}
            prior_state=@{values=@{outputs=$current;root_module=@{resources=@($ready);child_modules=@(@{resources=@($jenkins,$archive)})}}}
            planned_values=@{root_module=@{resources=@($stop,$prepare);child_modules=@(@{resources=@($jenkins,$archiveAfter)})}}
            resource_changes=@(
                @{address=$jenkins.address;mode='managed';change=@{actions=@('no-op')}}
                @{address=$archive.address;mode='managed';change=@{actions=@('update');before=$archive.values;after=$archiveAfter.values;after_unknown=@{}}}
                @{address=$ready.address;mode='managed';change=@{actions=@('delete')}}
                @{address=$stop.address;mode='managed';change=@{actions=@('create')}}
                @{address=$prepare.address;mode='managed';change=@{actions=@('create')}}
            )
        }
    }
    $fixture.state = @{values=($fixture.plan.prior_state.values | ConvertTo-Json -Depth 30 | ConvertFrom-Json)}
    return $fixture
}

function Invoke-Fixture {
    param([string]$Name, [hashtable]$Fixture, [string]$ExpectedError, [switch]$NoArchive, [switch]$RetryPreparation)
    $Fixture | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $temp 'fixture.json')
    Set-Content -LiteralPath (Join-Path $temp 'destroy.tfplan') -Value 'mock plan'
    $appliedPath = Join-Path $temp 'applied'
    Remove-Item -LiteralPath $appliedPath -ErrorAction SilentlyContinue
    $arguments = @('-NoProfile', '-NonInteractive', '-File', (Join-Path $temp 'run-fixture.ps1'))
    if (-not $NoArchive) { $arguments += '-DeleteArchive' }
    if ($RetryPreparation) { $arguments += '-RetryPreparation' }
    $output = & pwsh @arguments
    $code = $LASTEXITCODE
    $message = $output -join "`n"
    $applied = Test-Path -LiteralPath $appliedPath
    if ($ExpectedError) {
        if ($code -ne 23 -or $applied -or $message -notmatch ('GUARD_REJECTED: ' + $ExpectedError)) {
            throw "Unexpected result for ${Name} (exit=$code, applied=$applied): $message"
        }
    } elseif ($code -ne 0 -or -not $applied -or $message -notmatch 'GUARD_ACCEPTED prompts=1') {
        throw "Approved plan was not applied in mock (exit=$code): $message"
    }
    Write-Host "PASS: $Name"
}

try {
    $f = New-Fixture
    $f.plan.resource_changes[0].change.actions = @('delete','create')
    Invoke-Fixture 'EC2 replacement' $f 'Replacement or unsupported'
    $f = New-Fixture
    $f.plan.resource_changes[0].change.actions = @('update')
    Invoke-Fixture 'EC2 modification' $f 'Unexpected update'
    $f = New-Fixture
    $f.plan.resource_changes[0].change.actions = @('delete')
    Invoke-Fixture 'EC2 deletion' $f 'Unexpected deletion'
    $f = New-Fixture
    $f.plan.resource_changes += @{address='aws_instance.unexpected';mode='managed';change=@{actions=@('create')}}
    Invoke-Fixture 'unexpected creation' $f 'Unexpected creation'
    $f = New-Fixture
    $f.plan.resource_changes[1].change.after.bucket = 'other-bucket'
    Invoke-Fixture 'archive identity change' $f 'Archive update does not match'
    $f = New-Fixture
    $f.plan.resource_changes[1].change.after.tags = @{Name='unexpected'}
    Invoke-Fixture 'archive unrelated attribute' $f 'Unexpected archive attribute'
    $f = New-Fixture
    $f.plan.resource_changes[1].change.after_unknown = @{tags=$true}
    Invoke-Fixture 'unknown archive attribute' $f 'Unknown archive update'
    $f = New-Fixture
    $f.plan.prior_state.values.root_module.resources = @()
    Invoke-Fixture 'targeted plan' $f 'Partial or targeted'
    $f = New-Fixture
    $f.plan.complete = $false
    Invoke-Fixture 'incomplete plan' $f 'Saved plan is incomplete'
    $f = New-Fixture
    $f.authenticated_account = '1' * 12
    Invoke-Fixture 'wrong authenticated account' $f 'Authenticated account mismatch'
    $f = New-Fixture
    $f.tamper = $true
    Invoke-Fixture 'modified saved plan' $f 'Saved plan changed after review'
    Invoke-Fixture 'approved preparation (mock only)' (New-Fixture)
    $f = New-Fixture
    $cleanup = $f.plan.planned_values.root_module.resources[1]
    $cleanup.values = @{name='AWS-RunShellScript';association_name='fixture-cleanup';targets=@(@{key='InstanceIds';values=@('fixture-bootstrap')});parameters=@{commands='fixture';executionTimeout='3600'};region='us-east-1';tags=@{Name='fixture'};wait_for_success_timeout_seconds=3900}
    $f.plan.prior_state.values.root_module.resources += $cleanup
    $f.state = @{values=($f.plan.prior_state.values | ConvertTo-Json -Depth 30 | ConvertFrom-Json)}
    $change = $f.plan.resource_changes[4]
    $change.action_reason = 'replace_because_tainted'
    $change.change = @{actions=@('delete','create');before=$cleanup.values;after=$cleanup.values;after_unknown=@{id=$true;association_id=$true}}
    Invoke-Fixture 'tainted cleanup requires opt-in' $f 'Replacement or unsupported'
    Invoke-Fixture 'identical tainted cleanup retry' $f -RetryPreparation
    $change.action_reason = 'replace_by_request'
    Invoke-Fixture 'requested replacement refused' $f 'Replacement or unsupported' -RetryPreparation
    $change.action_reason = 'replace_because_tainted'
    $change.change.after = ($cleanup.values | ConvertTo-Json -Depth 30 | ConvertFrom-Json -AsHashtable)
    $change.change.after.parameters.commands = 'unexpected'
    Invoke-Fixture 'modified cleanup retry refused' $f 'Cleanup retry configuration mismatch' -RetryPreparation
    $f = New-Fixture
    $f.plan.resource_changes[0].change.actions = @('delete','create')
    $f.plan.resource_changes[0].action_reason = 'replace_because_tainted'
    Invoke-Fixture 'EC2 retry replacement refused' $f 'Replacement or unsupported' -RetryPreparation
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}

# Expected rejection fixtures return nonzero from their child process.
# Reaching here means every assertion passed; do not propagate that exit code.
exit 0
