# End-to-End CI/CD Pipeline on AWS EKS

## Project Overview

An end-to-end DevOps project designed to automate
infrastructure provisioning, application building,
testing, code quality analysis, containerization,
security scanning, Kubernetes deployment and monitoring
on AWS.

The project uses a lightweight Java Spring Boot
application to demonstrate the complete software
delivery lifecycle.

## Technology Stack

| Category | Technologies |
|----------|--------------|
| Cloud | AWS |
| Region | us-east-1 (N. Virginia) |
| Infrastructure as Code | Terraform |
| Programming | Java 21 |
| Framework | Spring Boot |
| Build Tool | Maven |
| Version Control | Git, GitHub |
| CI/CD | Jenkins |
| Code Quality | SonarQube |
| Containerization | Docker |
| Security Scanning | Trivy |
| Container Registry | Amazon ECR |
| Orchestration | Amazon EKS |
| Load Balancing | AWS ALB |
| Monitoring | Prometheus, Grafana |
| Automation | Bash Shell Scripting |

## CI/CD Workflow

Developer
-> GitHub
-> Jenkins
-> Maven Build and Test
-> SonarQube Quality Gate
-> Docker Build
-> Trivy Security Scan
-> Amazon ECR
-> Amazon EKS
-> AWS Application Load Balancer
-> Prometheus and Grafana

## Application Endpoints

| Endpoint | Description |
|----------|-------------|
| / | Application dashboard |
| /api/info | Application information |
| /api/health | Application health |
| /api/version | Application version |
| /actuator/health | Spring Boot health |
| /actuator/health/liveness | Kubernetes liveness |
| /actuator/health/readiness | Kubernetes readiness |
| /actuator/prometheus | Prometheus metrics |

## Local Application Setup

Prerequisites:

- Java 21
- Apache Maven
- Git

Build the application:

```bash
cd application
mvn clean verify
```

Run the application:

```bash
java -jar target/devops-java-app.jar
```

Access the application:

http://localhost:8080

## Security Design

- IAM role-based AWS authentication
- No hardcoded AWS credentials
- Private Kubernetes worker nodes
- Non-root application containers
- Container vulnerability scanning
- SonarQube quality gates
- Terraform remote state management
- Kubernetes health probes

## Project Status

The root Terraform configuration orchestrates infrastructure, Jenkins and SonarQube setup, EKS add-ons, monitoring, initial build and application readiness. The validation workflow checks Terraform, scripts, bootstrap size, monitoring chart and Java 21 tests. Live provisioning, runtime service verification and safe full destruction remain pending. Do not apply this integration branch until the destruction safeguards are ready. The legacy development stack and state bootstrap are retained for recovery/reference.

## Application and Infrastructure Observability

The project includes a Kubernetes-native monitoring
configuration using Prometheus, Grafana and Alertmanager.

### Monitoring Features

- Helm-based monitoring installation.
- Spring Boot Actuator and Micrometer integration.
- Automated application discovery using ServiceMonitor.
- Custom Grafana dashboard with 12 visualization panels.
- 10 application and infrastructure alerting rules.
- HTTP throughput, latency and error-rate monitoring.
- JVM heap and thread monitoring.
- Kubernetes CPU, memory and replica monitoring.
- Private ClusterIP monitoring services.
- Automated monitoring installation and verification.
- Controlled monitoring cleanup.

### Monitoring Validation

| Validation | Result |
|---|---|
| Helm chart lint | Passed |
| Rendered Kubernetes resources | 119 |
| Custom alert rules | 10 validated |
| Grafana dashboard panels | 12 |
| Dashboard PromQL expressions | 16 validated |
| Public monitoring services | 0 |

### Monitoring Automation

| Script | Purpose |
|---|---|
| scripts/install-monitoring.sh | Install monitoring stack |
| scripts/verify-monitoring.sh | Verify monitoring health |
| scripts/uninstall-monitoring.sh | Remove monitoring stack |

For detailed installation and access instructions,
see [Monitoring Setup](docs/monitoring-setup.md).

### Implementation Status

The monitoring configuration has passed offline validation.
Live AWS EKS deployment and runtime verification are pending.


## Safe destruction

Use the two-stage [safe destruction guide](docs/safe-destruction.md). Never run a direct destroy against a live cluster without preparation. The state bootstrap and backups are outside this cleanup procedure.

## AWS console access

After successful root deployment, `terraform output -json aws_console_urls` lists AWS console entry points and `terraform output application_url` returns the application URL. Administration uses the AWS console Session Manager browser shell; private web dashboards are not directly exposed. See [AWS console and private administration](docs/secure-browser-access.md).

## Legacy deployment instructions (reference only)

The following instructions describe the older `terraform/environments/dev` stack, not the automated root deployment. Do not use them to deploy the current root stack. Preserve existing backend state and backups.


The supported region is currently us-east-1. Use a dedicated deployment checkout
and authorized AWS credentials. Prefer temporary credentials. Terraform and AWS CLI
use the same process environment; do not put secrets in Terraform variables,
backend files, shell history or Jenkins configuration.

For a new deployment using a dedicated IAM user with long-lived keys, enter credentials in PowerShell 7. Prefer temporary credentials where available; CloudShell uses its own session.

```powershell
$env:AWS_ACCESS_KEY_ID = (Read-Host "AWS access key ID").Trim()
$secret = Read-Host "AWS secret access key" -AsSecureString
$env:AWS_SECRET_ACCESS_KEY = [System.Net.NetworkCredential]::new("", $secret).Password.Trim()
Remove-Variable secret
Remove-Item Env:AWS_SESSION_TOKEN,Env:AWS_PROFILE,Env:AWS_DEFAULT_PROFILE -ErrorAction SilentlyContinue
$env:AWS_REGION = "us-east-1"
$env:AWS_DEFAULT_REGION = "us-east-1"
$env:AWS_EC2_METADATA_DISABLED = "true"
$env:AWS_PAGER = ""
$env:AWS_CONFIG_FILE = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
$env:AWS_SHARED_CREDENTIALS_FILE = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
if ($env:AWS_ACCESS_KEY_ID -notmatch '^AKIA[A-Z0-9]{16}$' -or $env:AWS_SECRET_ACCESS_KEY.Length -ne 40) { throw "Invalid IAM key format" }
aws sts get-caller-identity --cli-connect-timeout 10 --cli-read-timeout 15
if ($LASTEXITCODE -ne 0) { throw "AWS authentication failed" }
```

Use a dedicated PowerShell 7 session. Do not continue if the returned identity is not the intended
deployment identity. CloudShell users may instead use its existing session.

The fresh setup below generates and saves a stable deployment ID automatically. Never regenerate it for an existing deployment. The empty default preserves the legacy bucket naming scheme.
Do not set a new ID against an existing bootstrap state. Preserve that state
and its bucket. The bootstrap output `backend_config` provides the bucket,
region, state key, locking and allowed account settings for the dev backend.
The generated backend must remain ignored by Git.

The default EC2 sizing is one t3.large Jenkins server and two t3.medium
workers (6 vCPUs total). Check regional quota, available capacity and EBS
encryption before provisioning. Configure one executor on the
built-in Jenkins node. Terraform writes the deployment targets to `/etc/devops/deployment.json`; the pipeline reads them automatically.

The current implementation is intended for one active deployment per AWS
account and region with default resource names. Separate buckets alone do
not isolate AWS resource names. The fresh setup below generates the backend;
live validation is pending.

After the session, clear process credentials:

```powershell
Remove-Item Env:AWS_ACCESS_KEY_ID,Env:AWS_SECRET_ACCESS_KEY,Env:AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
# Close this dedicated PowerShell session to discard the other environment overrides.
```

Do not delete shared AWS profiles or existing Terraform state as part of
credential cleanup. Preserve secure access for future plan and destroy operations.


### Initialize a fresh deployment

Run the following in PowerShell 7 from a fresh repository checkout, after
entering credentials as described above. This creates only the state bucket
after Terraform's interactive approval, then initializes the dev backend and
plans the infrastructure. It does not apply the dev plan. Do not use this
fresh-deployment procedure to resume an existing deployment.

```powershell
& {
    $ErrorActionPreference = "Stop"
    function Check { if ($LASTEXITCODE -ne 0) { throw "Command failed: $LASTEXITCODE" } }
    $root = (Get-Location).Path
    $boot = Join-Path $root "terraform/bootstrap"
    $dev = Join-Path $root "terraform/environments/dev"
    if ((Test-Path "$boot/terraform.tfstate") -or
        (Test-Path "$boot/terraform.tfvars") -or
        (Test-Path "$boot/terraform.tfvars.json") -or
        (Test-Path "$dev/backend.tf.json") -or
        (Test-Path "$dev/backend.tf") -or
        (Test-Path "$dev/terraform.tfvars") -or
        (Test-Path "$boot/.terraform") -or
        (Test-Path "$dev/.terraform")) {
        throw "Existing deployment configuration detected; resume it instead."
    }
    $identity = aws sts get-caller-identity --output json
    Check
    $identity = $identity | ConvertFrom-Json
    $admin = $identity.Arn
    if ($admin -notmatch '^arn:aws:iam::[0-9]{12}:(user|role)/.+$') {
        $admin = Read-Host "Enter the authorized IAM user or role ARN (not STS session ARN)"
    }
    if ($admin -notmatch ("^arn:aws:iam::" + $identity.Account + ":(user|role)/.+$")) {
        throw "Invalid EKS administrator ARN"
    }
    $id = (Get-Date -Format yyyyMMdd) + "-" + ([guid]::NewGuid().ToString("N").Substring(0,8))
    $zones = aws ec2 describe-availability-zones --region us-east-1 --filters 'Name=state,Values=available' 'Name=zone-type,Values=availability-zone' --query "AvailabilityZones[].ZoneName" --output json
    Check
    $zones = @($zones | ConvertFrom-Json | Sort-Object | Select-Object -First 2)
    if ($zones.Count -ne 2) { throw "Two availability zones required" }
    $quota = aws service-quotas get-service-quota --service-code ec2 --quota-code L-1216C47A --region us-east-1 --query Quota.Value --output text
    Check
    if ([double]$quota -lt 6) { throw "At least six available standard vCPUs required" }
    $active = aws ec2 describe-instances --region us-east-1 --filters 'Name=instance-state-name,Values=pending,running,stopping,shutting-down' --query "Reservations[].Instances[].InstanceId" --output json
    Check
    if (@($active | ConvertFrom-Json | Where-Object { $_ }).Count) { throw "Review existing EC2 capacity first" }
    $encrypted = aws ec2 get-ebs-encryption-by-default --region us-east-1 --query EbsEncryptionByDefault --output text
    Check
    if ($encrypted -notmatch "^true$") { throw "Enable regional EBS default encryption before deployment" }
    @{ deployment_id = $id } | ConvertTo-Json | Set-Content "$boot/terraform.tfvars.json" -Encoding utf8
    Push-Location $boot
    try {
        terraform init
        Check
        terraform validate
        Check
        terraform apply
        Check
        $cfg = terraform output -json backend_config
        Check
        $cfg = $cfg | ConvertFrom-Json
    } finally { Pop-Location }
    aws s3api head-bucket --bucket $cfg.bucket --expected-bucket-owner $identity.Account --region us-east-1
    Check
    $backend = @{ terraform = @{ backend = @{ s3 = $cfg } } } | ConvertTo-Json -Depth 10
    $backend | Set-Content "$dev/backend.tf.json" -Encoding utf8
    $vars = Get-Content "$dev/terraform.tfvars.example" -Raw
    $vars = $vars -replace 'arn:aws:iam::ACCOUNT-ID:user/ADMIN-USERNAME', $admin
    $prefix = "devops-$id"
    $names = @{ name_prefix = $prefix; vpc_name = "$prefix-vpc"; eks_cluster_name = "$prefix-eks"; ecr_repository_name = "$prefix-app" }
    foreach ($name in $names.Keys) {
        $pattern = '(?m)^' + $name + '\s*=.*$'
        if ($vars -notmatch $pattern) { throw "Missing variable: $name" }
        $vars = [regex]::Replace($vars, $pattern, ($name + ' = "' + $names[$name] + '"'))
    }
    $vars = [regex]::Replace($vars, '(?s)availability_zones\s*=\s*\[.*?\]', ('availability_zones = ' + (ConvertTo-Json -InputObject $zones -Compress)))
    $vars | Set-Content "$dev/terraform.tfvars" -Encoding utf8
    Push-Location $dev
    try {
        terraform init
        Check
        terraform validate
        Check
        terraform plan -out=deployment.tfplan
        Check
    } finally { Pop-Location }
}
```

Keep bootstrap state, deployment variables and backend securely backed up outside Git. Review the plan and costs before applying. Resume existing deployments rather than regenerating their IDs.

### Deployment-specific targets

The fresh setup generates unique IAM prefixes, VPC, EKS and ECR names. Jenkins reads its targets automatically from `/etc/devops/deployment.json`. Export EKS_CLUSTER to the actual cluster name before running administrative Bash scripts. Use the correct deployment checkout and state for every operation. Concurrent deployment capacity is not guaranteed; the conservative EC2 preflight still requires no active instances.

### CloudShell provisioning

Open an authorized AWS CloudShell session in us-east-1. Use a dedicated
checkout of the reviewed branch. CloudShell provides session credentials;
do not run aws configure or copy administrator keys to Jenkins.

Install Terraform in the current session (Linux x86_64 or arm64).
The checksum is retrieved from the official release server over HTTPS.

```bash
(
set -euo pipefail
version=1.17.2
case "$(uname -m)" in
  x86_64) arch=amd64 ;;
  aarch64) arch=arm64 ;;
  *) echo "Unsupported architecture"; exit 1 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
archive="terraform_${version}_linux_${arch}.zip"
base="https://releases.hashicorp.com/terraform/$version"
curl -fsSLO "$base/$archive"
curl -fsSLO "$base/terraform_${version}_SHA256SUMS"
grep -F "  $archive" "terraform_${version}_SHA256SUMS" | sha256sum -c -
mkdir -p "$HOME/bin"
unzip -o "$archive" -d "$HOME/bin"
)
export PATH="$HOME/bin:$PATH"
terraform version
```

From the repository root, run the following once for a fresh deployment.
It checks account identity, regional capacity and encryption, generates
a stable deployment ID and configuration, and creates a bootstrap plan
only. No AWS resources are created by this block.

```bash
(
set -euo pipefail
umask 077
export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_PAGER=""
boot=terraform/bootstrap
dev=terraform/environments/dev
for f in "$boot/terraform.tfstate" "$boot/terraform.tfvars" "$boot/terraform.tfvars.json" "$boot/expected-account.tfvars.json" "$boot/.terraform" "$dev/backend.tf" "$dev/backend.tf.json" "$dev/terraform.tfvars" "$dev/terraform.tfvars.json" "$dev/.terraform"; do
  test ! -e "$f" || { echo "Existing deployment: resume instead"; exit 1; }
done
account=$(aws sts get-caller-identity --query Account --output text)
[[ "$account" =~ ^[0-9]{12}$ ]]
read -r -p "Authorized EKS IAM user or role ARN: " admin
[[ "$admin" =~ ^arn:aws:iam::${account}:(user|role)/.+$ ]]
zones=$(aws ec2 describe-availability-zones --filters Name=state,Values=available Name=zone-type,Values=availability-zone --query 'AvailabilityZones[].ZoneName' --output json)
quota=$(aws service-quotas get-service-quota --service-code ec2 --quota-code L-1216C47A --query Quota.Value --output text)
active=$(aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,shutting-down --query 'Reservations[].Instances[].InstanceId' --output json)
encrypted=$(aws ec2 get-ebs-encryption-by-default --query EbsEncryptionByDefault --output text)
[[ "${encrypted,,}" == true ]]
export account admin zones quota active
python3 - <<'PY'
import os,json,re,datetime,secrets,pathlib
assert float(os.environ["quota"]) >= 6, "Insufficient vCPU quota"
assert not json.loads(os.environ["active"]), "Review existing EC2 capacity"
zones=sorted(json.loads(os.environ["zones"]))[:2]
assert len(zones)==2
id=datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d")+"-"+secrets.token_hex(4)
prefix="devops-"+id
boot=pathlib.Path("terraform/bootstrap")
dev=pathlib.Path("terraform/environments/dev")
values={"name_prefix":prefix,"vpc_name":prefix+"-vpc","eks_cluster_name":prefix+"-eks","ecr_repository_name":prefix+"-app","eks_admin_principal_arn":os.environ["admin"],"availability_zones":zones}
text=(dev/"terraform.tfvars.example").read_text()
for key,value in values.items():
    pattern=r"(?m)^"+key+r"\s*=\s*"+(r"\[[\s\S]*?\]" if isinstance(value,list) else r'"[^"\n]*"')
    text,count=re.subn(pattern,lambda m:key+" = "+json.dumps(value),text)
    assert count==1,key
(boot/"terraform.tfvars.json").write_text(json.dumps({"deployment_id":id})+"\n")
(boot/"expected-account.tfvars.json").write_text(json.dumps({"expected_account":os.environ["account"]})+"\n")
(dev/"terraform.tfvars").write_text(text)
PY
terraform -chdir="$boot" init -input=false
terraform -chdir="$boot" validate
terraform -chdir="$boot" plan -out=bootstrap.tfplan
)
```

Review the bootstrap plan before explicitly applying it. Only after approval,
run the next block to create the state bucket and prepare the main plan.
This creates billable storage if approved; it does not apply the main plan.

```bash
(
set -euo pipefail
umask 077
export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_PAGER=""
boot=terraform/bootstrap
dev=terraform/environments/dev
expected=$(python3 -c 'import json; print(json.load(open("terraform/bootstrap/expected-account.tfvars.json"))["expected_account"])')
account=$(aws sts get-caller-identity --query Account --output text)
[[ "$account" == "$expected" ]] || { echo "AWS account mismatch"; exit 1; }
read -r -p "Type APPLY-BOOTSTRAP to create the state bucket: " answer
[[ "$answer" == APPLY-BOOTSTRAP ]]
terraform -chdir="$boot" apply bootstrap.tfplan
cfg=$(terraform -chdir="$boot" output -json backend_config)
account=$(aws sts get-caller-identity --query Account --output text)
bucket=$(printf '%s' "$cfg" | python3 -c 'import json,sys; print(json.load(sys.stdin)["bucket"])')
aws s3api head-bucket --bucket "$bucket" --expected-bucket-owner "$account"
printf '%s' "$cfg" | python3 -c 'import json,sys; print(json.dumps({"terraform":{"backend":{"s3":json.load(sys.stdin)}}},indent=2))' > "$dev/backend.tf.json"
terraform -chdir="$dev" init -input=false
terraform -chdir="$dev" validate
terraform -chdir="$dev" plan -out=deployment.tfplan
)
```

Keep the bootstrap state and generated files in a secure backup outside Git.
CloudShell home storage is limited; check free space before provider downloads. Back up the ignored expected-account.tfvars.json identity guard with the deployment files. The guard checks the account before applying, but is not a provider-level account restriction.
If a step fails, inspect existing state and resume rather than rerunning the
fresh setup. Do not grant Jenkins infrastructure administrator permissions.
Private EKS administration requires authorized network connectivity and a
separate administrator identity. Live provisioning remains unverified.
