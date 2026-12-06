# Validation and acceptance checklist

## Offline evidence

The implementation baseline [254a8f7](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/commit/254a8f7bcf06e5390aeb51b741a84c06a98a3801) passed [workflow 47688596307](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/runs/47688596307).

| Check | Verified scope |
|---|---|
| Terraform | Formatting and validate for root, legacy dev and bootstrap |
| Removed components | Tracked-reference scan |
| Bash and PowerShell | Syntax validation |
| Destruction guard | Nine mocked PowerShell scenarios, including approved full destruction and rejection of partial plans |
| Python | Initial-build and destruction-preparation tests using simulated dependencies |
| EC2 bootstrap | Compressed payload measurement and rendered Bash syntax |
| Monitoring | Pinned Helm chart lint and template rendering |
| Security | Basic tracked credential/account-identifier pattern scan |
| Java | Java 21 Maven clean verify |

CI does not authenticate to AWS, verify a real Terraform plan, install Jenkins, run a live quality gate or provision a cluster. The PowerShell tests use mocks, not real AWS destruction. The credential scan is not a complete secret/history audit. Documentation changes require their own successful workflow before release.

## Phase 12 live acceptance — all pending

Record the reviewed commit, region, deployment ID and test date privately. Do not record credentials or sensitive state in Git.

| Stage | Acceptance evidence |
|---|---|
| Authorization and cost | Reviewed account, budget, quota and plan |
| Terraform apply | Successful root apply with preserved state |
| Networking and compute | Two worker nodes Ready; SSM access; correct subnet/SG configuration |
| Jenkins and SonarQube | Authenticated readiness, installed dependency inventory, successful webhook |
| CI/CD | Maven/JUnit, quality gate, Trivy, immutable ECR image, successful rollout |
| Application | ALB healthy targets and correct public endpoint/version |
| Monitoring | Healthy scrape targets, ten rules, dashboard provisioning and metric evidence |
| Scaling and rollback | Controlled load test and a second safe revision; verify actual rollback |
| Logging | Confirm each configured delivery path and archive permissions |
| Cleanup | SSM preparation success, reviewed destroy plan, guard approval, state and console residual checks |

No checkbox should be marked as passed on the basis of offline CI alone.

## Phase 13 completion

Architecture, deployment, troubleshooting, monitoring, security, logging and teardown documentation can be completed offline. Final project evidence, tested dependency pins, measured cost, runtime screenshots and known live issues remain pending until Phase 12. Report observed results, not estimates or claims of production readiness.
