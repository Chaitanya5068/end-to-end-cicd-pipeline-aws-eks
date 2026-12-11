# Dot-source once per PowerShell session from the repository root.
$global:DevopsTerraformRoot = (Split-Path $PSScriptRoot -Parent)
function global:terraform {
    $native = (Get-Command terraform.exe -CommandType Application -ErrorAction Stop).Source
    if ($args.Count -eq 0 -or $args[0] -cne 'destroy' -or (Get-Location).Path -ne $global:DevopsTerraformRoot) {
        & $native @args
        return
    }
    if ($args.Count -ne 1) { throw 'Guarded destroy accepts no extra arguments; use the documented recovery procedure.' }
    & (Join-Path $global:DevopsTerraformRoot 'scripts/safe-destroy.ps1') -TerraformExe $native
}
Write-Host 'Safe destruction interface enabled for this repository in this PowerShell session.'
