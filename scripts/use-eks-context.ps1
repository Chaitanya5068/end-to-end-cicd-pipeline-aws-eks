# Configure the current PowerShell session for private EKS.

$ErrorActionPreference = "Stop"

$projectRoot = Split-Path $PSScriptRoot -Parent
$kubeConfig = Join-Path $projectRoot ".kube\eks-admin-config"

if (-not (Test-Path $kubeConfig)) {
    throw "Kubeconfig missing. Run scripts\connect-eks.ps1 first."
}

$env:KUBECONFIG = $kubeConfig
$env:AWS_REGION = "us-east-1"
$env:AWS_DEFAULT_REGION = "us-east-1"
$env:AWS_PAGER = ""

Write-Host "`n===== KUBERNETES CONTEXT =====" -ForegroundColor Cyan

kubectl config current-context

if ($LASTEXITCODE -ne 0) {
    throw "Unable to read Kubernetes context."
}

Write-Host "`n===== EKS CONNECTIVITY =====" -ForegroundColor Cyan

kubectl --request-timeout=15s get nodes

if ($LASTEXITCODE -ne 0) {
    throw "EKS connectivity failed. Check the SSM tunnel."
}

Write-Host "`n===== ADMINISTRATOR ACCESS =====" -ForegroundColor Cyan

$canAdmin = kubectl auth can-i create clusterroles

if ($LASTEXITCODE -ne 0 -or $canAdmin -ne "yes") {
    throw "Required administrator access is unavailable."
}

Write-Host "[PASS] Private EKS administrator connection established" -ForegroundColor Green
Write-Host "KUBECONFIG: $env:KUBECONFIG"
