[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/confirm-destroy.ps1'
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$oldAccount = $env:TF_VAR_expected_account_id
New-Item -ItemType Directory -Path (Join-Path $temp 'scripts') -Force | Out-Null
Copy-Item $source (Join-Path $temp 'scripts/confirm-destroy.ps1')
Push-Location $temp
try {
    $env:TF_VAR_expected_account_id = '0' * 12
    $global:DevOpsDestroyTestFixture = @{}
    $script:guard = Join-Path $temp 'scripts/confirm-destroy.ps1'
    $global:DevOpsDestroyTestFixture.planPath = Join-Path $temp 'destroy.tfplan'
    function terraform {
        $global:LASTEXITCODE = 0
        switch ($args[0]) {
            'output' { $global:DevOpsDestroyTestFixture.current | ConvertTo-Json -Depth 30 -Compress }
            'show' { $global:DevOpsDestroyTestFixture.plan | ConvertTo-Json -Depth 30 -Compress }
            'apply' { $global:DevOpsDestroyTestFixture.applied = $true }
            default { throw 'Unexpected mock command' }
        }
    }
    function Read-Host {
        param([string]$Prompt)
        $global:DevOpsDestroyTestFixture.prompts++
        if ($global:DevOpsDestroyTestFixture.prompts -eq 1) { return 'VERIFIED' }
        if ($global:DevOpsDestroyTestFixture.tamper) { Set-Content -LiteralPath $global:DevOpsDestroyTestFixture.planPath -Value 'modified' }
        return 'DESTROY-abcdef123456'
    }
    function Reset-Fixture {
        $global:DevOpsDestroyTestFixture.applied = $false
        $global:DevOpsDestroyTestFixture.prompts = 0
        $global:DevOpsDestroyTestFixture.tamper = $false
        Set-Content -LiteralPath $global:DevOpsDestroyTestFixture.planPath -Value 'mock plan'
        $global:DevOpsDestroyTestFixture.current = @{
            deployment_id = @{value='abcdef123456'}
            destroy_prepared = @{value='association-fixture'}
            deployment_status = @{value='DESTROY_PREPARATION_REQUESTED'}
            expected_account_id = @{value=$env:TF_VAR_expected_account_id}
            logs_bucket_name = @{value='fixture-project-logs'}
        }
        $global:DevOpsDestroyTestFixture.plan = @{
            applyable=$true; complete=$true; errored=$false
            variables=@{expected_account_id=@{value=$env:TF_VAR_expected_account_id};prepare_destroy=@{value=$true};delete_log_archive=@{value=$true}}
            prior_state=@{values=@{outputs=$global:DevOpsDestroyTestFixture.current;root_module=@{
                resources=@(@{address='random_id.deployment';mode='managed';values=@{}})
                child_modules=@(@{resources=@(@{address='module.logging.aws_s3_bucket.logs';mode='managed';values=@{bucket='fixture-project-logs';force_destroy=$true}})})
            }}}
            resource_changes=@(
                @{address='random_id.deployment';mode='managed';change=@{actions=@('delete')}}
                @{address='module.logging.aws_s3_bucket.logs';mode='managed';change=@{actions=@('delete')}}
            )
        }
    }
    function Assert-Refused([string]$Name, [string]$Pattern, [switch]$NoArchive) {
        $failure = $null
        try { & $script:guard -PlanPath $global:DevOpsDestroyTestFixture.planPath -DeleteArchive:(-not $NoArchive) } catch { $failure = $_ }
        if ($null -eq $failure -or $failure.Exception.Message -notmatch $Pattern -or $global:DevOpsDestroyTestFixture.applied) {
            throw "Unexpected result for ${Name}: $failure"
        }
        Write-Host "PASS: $Name"
    }
    Reset-Fixture
    $global:DevOpsDestroyTestFixture.plan.resource_changes = @($global:DevOpsDestroyTestFixture.plan.resource_changes[0])
    Assert-Refused 'targeted plan' 'Partial or targeted'
    Reset-Fixture
    $global:DevOpsDestroyTestFixture.plan.variables.expected_account_id.value = '1' * 12
    Assert-Refused 'wrong account' 'Account mismatch'
    Reset-Fixture
    $global:DevOpsDestroyTestFixture.plan.variables.delete_log_archive.value = $false
    Assert-Refused 'archive state disagrees with approval' 'Archive force_destroy' -NoArchive
    Reset-Fixture
    $global:DevOpsDestroyTestFixture.plan.prior_state.values.root_module.child_modules[0].resources[0].values.bucket = 'unrelated-bucket'
    Assert-Refused 'wrong archive' 'archive identity mismatch'
    Reset-Fixture
    $global:DevOpsDestroyTestFixture.plan.resource_changes[0].change.actions = @('delete','create')
    Assert-Refused 'replacement' 'destroy-only plan'
    Reset-Fixture
    $global:DevOpsDestroyTestFixture.tamper = $true
    Assert-Refused 'modified saved plan' 'changed after review'
    Reset-Fixture
    & $script:guard -PlanPath $global:DevOpsDestroyTestFixture.planPath -DeleteArchive
    if (-not $global:DevOpsDestroyTestFixture.applied -or $global:DevOpsDestroyTestFixture.prompts -ne 2) { throw 'Approved plan was not applied in mock' }
    Write-Host 'PASS: approved full destruction (mock only)'
} finally {
    Pop-Location
    Remove-Variable -Name DevOpsDestroyTestFixture -Scope Global -ErrorAction SilentlyContinue
    $env:TF_VAR_expected_account_id = $oldAccount
    Remove-Item -LiteralPath $temp -Recurse -Force
}
