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

## Live acceptance — operator-confirmed completion

On 12 December 2026 the project operator confirmed completion of all nine live testing phases listed below. The confirmation is recorded as operator-reported acceptance; it does not imply independent review of every feature's runtime logs or that each test was run on the latest documentation commit.

| Phase | Acceptance scope | Status |
|---|---|---|
| 1 | Final infrastructure deployment | Completed — operator-confirmed |
| 2 | Jenkins, SonarQube, Trivy and application | Completed — operator-confirmed |
| 3 | Monitoring and centralized logging | Completed — operator-confirmed |
| 4 | HPA and Cluster Autoscaler testing | Completed — operator-confirmed |
| 5 | Pipeline notifications and cost audit | Completed — operator-confirmed |
| 6 | Application rollback | Completed — operator-confirmed |
| 7 | Backup and disaster recovery testing | Completed — operator-confirmed |
| 8 | Evidence and screenshot collection | Completed — operator-confirmed |
| 9 | Guarded infrastructure destruction | Completed — operator-confirmed; prior teardown log recorded |

### Evidence boundaries

The 11 December 2026 teardown log records successful preparation approval, operator SSM confirmation, backup teardown check, 132 managed objects destroyed and empty Terraform state. The operator subsequently reported completing AWS residual checks. Local Terraform validation passed after removing stale temporary variables and synchronizing the cleanup correction. See [cleanup report](cleanup-report.md).

The earlier feature-branch push workflow for commit `328a16c` completed successfully. Separate live evidence for retesting that specific environment-variable restoration correction has not been provided.

Earlier bounded load tests did not reach the HPA CPU target, and earlier backup metadata checks did not establish a full restore. Those observations remain historical results; the later operator confirmation reports completion of the broader scaling and recovery phases. Exact scaling events, restoration steps, notification receipts, release/test identifiers and screenshot contents have not been independently reviewed here.

Record the reviewed commit, region, deployment ID and actual test dates privately when evidence is available. Do not record credentials or sensitive state in Git. Measured AWS expenditure, savings, recovery time and recovery point remain undocumented; CI success is not a substitute for live evidence.

## Release tree regression coverage

Standalone tests are archived at commit `d5cfb80` and staged temporarily by CI against the current source tree. Maven application tests remain tracked. Legacy Terraform roots are archived, not destroyed or migrated. New regression tests require an updated reviewed archive pin.

## Release decision

For future releases, require successful CI and authorized acceptance appropriate to the changes, including safe cleanup. Record actual evidence and unresolved issues. Review the configured Jenkins repository branch before deployment. The existing portfolio acceptance status is operator-confirmed; no new AWS run is required solely to update this documentation. No production readiness or measured cost claim is made.
