# Secure private EKS connectivity using AWS Systems Manager.

$ErrorActionPreference = "Stop"
$env:AWS_PAGER = ""

$region = "us-east-1"
$localPort = 16443

$projectRoot = Split-Path $PSScriptRoot -Parent
$terraformDir = Join-Path $projectRoot "terraform\environments\dev"
$kubeDir = Join-Path $projectRoot ".kube"
$kubeConfig = Join-Path $kubeDir "eks-admin-config"

function Invoke-Checked {
    param(
        [string]$Command,
        [string[]]$Arguments
    )

    $result = & $Command @Arguments

    if ($LASTEXITCODE -ne 0) {
        throw "$Command failed."
    }

    return $result
}

Write-Host "`n===== REQUIRED TOOLS =====" -ForegroundColor Cyan

foreach ($tool in @(
    "aws",
    "terraform",
    "kubectl",
    "session-manager-plugin"
)) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required tool missing: $tool"
    }

    Write-Host "[PASS] $tool"
}

Write-Host "`n===== TERRAFORM OUTPUTS =====" -ForegroundColor Cyan

Push-Location $terraformDir

try {
    $instanceId = Invoke-Checked `
        -Command "terraform" `
        -Arguments @("output", "-raw", "jenkins_instance_id")

    $clusterName = Invoke-Checked `
        -Command "terraform" `
        -Arguments @("output", "-raw", "eks_cluster_name")
}
finally {
    Pop-Location
}

$instanceId = ([string]$instanceId).Trim()
$clusterName = ([string]$clusterName).Trim()

if ($instanceId -notmatch '^i-[a-f0-9]+$') {
    throw "Invalid Jenkins instance ID."
}

if ($clusterName -ne "devops-eks-cluster") {
    throw "Unexpected EKS cluster name: $clusterName"
}

Write-Host "Jenkins instance: $instanceId"
Write-Host "EKS cluster: $clusterName"

Write-Host "`n===== AWS AUTHENTICATION =====" -ForegroundColor Cyan

$identity = Invoke-Checked `
    -Command "aws" `
    -Arguments @(
        "sts", "get-caller-identity",
        "--region", $region,
        "--output", "json"
    ) | ConvertFrom-Json

Write-Host "Authenticated identity: $($identity.Arn)"

Write-Host "`n===== EKS CLUSTER DETAILS =====" -ForegroundColor Cyan

$cluster = (
    Invoke-Checked `
        -Command "aws" `
        -Arguments @(
            "eks", "describe-cluster",
            "--name", $clusterName,
            "--region", $region,
            "--output", "json"
        ) | ConvertFrom-Json
).cluster

if ($cluster.status -ne "ACTIVE") {
    throw "EKS cluster is not ACTIVE."
}

if ($cluster.resourcesVpcConfig.endpointPublicAccess) {
    throw "Unexpected public EKS endpoint."
}

if (-not $cluster.resourcesVpcConfig.endpointPrivateAccess) {
    throw "Private EKS endpoint is disabled."
}

$clusterArn = $cluster.arn
$endpointHost = ([uri]$cluster.endpoint).Host

Write-Host "Cluster status: $($cluster.status)"
Write-Host "Private endpoint: $endpointHost"

Write-Host "`n===== SSM AGENT STATUS =====" -ForegroundColor Cyan

$ssmStatus = Invoke-Checked `
    -Command "aws" `
    -Arguments @(
        "ssm", "describe-instance-information",
        "--filters", "Key=InstanceIds,Values=$instanceId",
        "--region", $region,
        "--query", "InstanceInformationList[0].PingStatus",
        "--output", "text"
    )

if ($ssmStatus -ne "Online") {
    throw "Jenkins instance is not online in Systems Manager."
}

Write-Host "[PASS] Jenkins SSM agent online"

Write-Host "`n===== LOCAL PORT VALIDATION =====" -ForegroundColor Cyan

$listener = Get-NetTCPConnection `
    -LocalPort $localPort `
    -State Listen `
    -ErrorAction SilentlyContinue

if ($listener) {
    throw "Local port $localPort is already in use."
}

Write-Host "[PASS] Local port $localPort available"

Write-Host "`n===== GENERATING DEDICATED KUBECONFIG =====" -ForegroundColor Cyan

New-Item -ItemType Directory `
    -Path $kubeDir `
    -Force | Out-Null

Invoke-Checked `
    -Command "aws" `
    -Arguments @(
        "eks", "update-kubeconfig",
        "--name", $clusterName,
        "--region", $region,
        "--kubeconfig", $kubeConfig
    ) | Write-Host

Invoke-Checked `
    -Command "kubectl" `
    -Arguments @(
        "--kubeconfig", $kubeConfig,
        "config", "set-cluster", $clusterArn,
        "--server=https://127.0.0.1:$localPort",
        "--tls-server-name=$endpointHost",
        "--insecure-skip-tls-verify=false"
    ) | Write-Host

Write-Host "[PASS] Dedicated kubeconfig configured"

Write-Host "`n===== STARTING SECURE SSM TUNNEL =====" -ForegroundColor Cyan

Write-Host "Local endpoint: https://127.0.0.1:$localPort"
Write-Host "Remote endpoint: ${endpointHost}:443"
Write-Host "Keep this terminal open."
Write-Host "Open another terminal and run:"
Write-Host ". .\scripts\use-eks-context.ps1"
Write-Host "Press Ctrl+C to close the tunnel."

$parameters = "host=$endpointHost,portNumber=443,localPortNumber=$localPort"

aws ssm start-session `
    --target $instanceId `
    --document-name AWS-StartPortForwardingSessionToRemoteHost `
    --parameters $parameters `
    --region $region

if ($LASTEXITCODE -ne 0) {
    throw "SSM tunnel failed."
}
