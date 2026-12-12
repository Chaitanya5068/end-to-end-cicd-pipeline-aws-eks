# Validation and acceptance checklist

## Offline evidence

The reviewed dependency-locking baseline [5eb77c4](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/commit/5eb77c4ac41662507041db603168e4b4fdd13a34) passed [workflow 48527298376](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/runs/48527298376). Subsequent commits require their own validation.

| Check | Verified scope |
|---|---|
| Terraform | Historical baseline: formatting, read-only provider initialization and validate for all three roots; current release CI validates the active root |
| Removed components | Tracked-reference scan |
| Bash and PowerShell | Syntax validation |
| Destruction guard | 15 final-destruction and 12 preparation scenarios implemented with mocked Terraform and AWS calls |
| Python | 26 tests at the preceding Jenkins-retry baseline, covering SDK, ephemeral inputs, build and cleanup safeguards |
| EC2 bootstrap | Compressed payload measurement and rendered Bash syntax |
| Monitoring | Pinned Helm chart lint and template rendering |
| Security | Basic tracked credential/account-identifier pattern scan |
| Java | Java 21 Maven clean verify |

CI does not authenticate to AWS, verify a real Terraform plan, install Jenkins, run a live quality gate or provision a cluster. The PowerShell tests use mocks, not real AWS destruction. The credential scan is not a complete secret/history audit. Documentation changes require their own successful workflow before release.

## Verified documentation baseline

Commit [6471924](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/commit/6471924b74835b7908fdb242af9195e8bda4ddd5) passed [Validate infrastructure run 48870448127](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/actions/runs/48870448127) with all 24 recorded job steps successful. This covers the active root Terraform configuration, archived regression suite, shell and PowerShell checks, automation safeguards, bootstrap payloads, both Helm charts, tracked credential checks and Maven application tests. It is offline CI evidence, not a fresh AWS acceptance run.

All seven WebP diagrams were retrieved from that commit and visually inspected; their Markdown references were checked. Browser-page layout was not independently inspected. The supplied overview and CI/CD illustrations are conceptual: actual infrastructure and deployment boundaries are described in [architecture](architecture.md) and [workflows](workflows.md).

## Live acceptance — partial evidence recorded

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

The 11 December 2026 teardown log records successful preparation approval, operator SSM confirmation, backup teardown check, 132 managed objects destroyed and empty Terraform state. The operator subsequently reported completing AWS residual checks. Local Terraform validation passed after removing stale temporary variables and synchronizing the cleanup correction. See [cleanup report](cleanup-report.md). The other acceptance rows remain open unless separately supported by live evidence; resource existence does not prove feature behavior.

The feature-branch push workflow for commit `328a16c` completed successfully. That result does not establish live runtime behavior of the environment-restoration correction.

No checkbox should be marked as passed on the basis of offline CI alone.

## Release tree regression coverage

Standalone tests are archived at commit `d5cfb80` and staged temporarily by CI against the current source tree. Maven application tests remain tracked. Legacy Terraform roots are archived, not destroyed or migrated. New regression tests require an updated reviewed archive pin.

## Release decision

Do not merge into main until the reviewed feature branch has passed CI and the authorized fresh live acceptance run, including cleanup. Record actual evidence and unresolved issues. Before release, review the default Jenkins repository branch and ensure it refers to the intended reviewed source; merging alone does not change that input. No production readiness or measured cost claim is made.
