# Live infrastructure cleanup and cost report

## Scope and result

- Test date: 11 December 2026.
- Region: us-east-1.
- Workload: automated root Terraform stack, feature branch.
- Live teardown source: commit `c37b389`; subsequent environment cleanup correction: `328a16c`.
- Evidence: operator-provided terminal logs and subsequent operator confirmation of AWS console checks. Raw state, credentials, account identifiers and unredacted logs are intentionally excluded.

| Check | Result |
|---|---|
| Preparation plan | 2 additions, 1 update, 5 deletions; guard accepted |
| SSM cleanup | Operator confirmed live verification at the guard prompt; raw SSM execution output not archived here |
| Final plan | 0 additions, 0 changes, 132 deletions |
| Backup guard | Passed; project-owned vault deletion completed |
| Final apply | 132 managed objects destroyed, no reported apply errors |
| Terraform state list | Empty |
| Terraform validate | Passed after temporary variable cleanup and synchronization of the correction |
| AWS residual-resource checks | Operator reported completion; no independent API inventory attached |

The 132 count includes Terraform-managed bookkeeping and objects, not 132 separately billable AWS services.

## Observed deletion durations

| Operation | Individual duration |
|---|---:|
| EKS managed node group | 8m 13s |
| EKS cluster | 3m 24s |
| NAT gateway | 52s |
| Bootstrap EC2 | 30s |
| Jenkins EC2 | 21s |
| Workload archive bucket | 5s |

These are individual provider-reported durations, not a measured total runtime or performance benchmark.

## Subsequent operator confirmation

On 12 December 2026, the project operator reported all nine live acceptance phases complete, including infrastructure deployment, delivery and security gates, monitoring and logging, autoscaling, notifications and cost auditing, rollback, backup and disaster recovery, evidence collection and guarded destruction. The recorded 11 December teardown evidence above is preserved unchanged. Additional phase-specific logs and screenshots have not been independently reviewed for this update. See [validation](validation.md).

## Cost closure

Project EKS, EC2, NAT, ECR, S3 archive, SNS, budgets, scheduled audit Lambda and other managed resources were removed according to the apply log. The operator reported verifying residual resources and Cost Explorer. No actual billed amount, currency total, billing export or final invoice was supplied, so measured spend and savings are **not available**. Billing data can lag; historical usage, retained backups, unrelated resources and the separate state backend can still incur charges. Do not interpret empty workload state as a zero-dollar bill.

## Lessons and limitations

- Required feature variables must be recovered for noninteractive preparation.
- Preserve deployed add-on versions and dashboard configuration instead of permitting incidental updates during teardown.
- The guard must reject unexpected managed changes; retain manual SSM and final approval checkpoints.
- Explicitly remove previously absent environment variables on exit. The correction passed offline CI and local Terraform validation; specific live retesting of that restoration path is not separately evidenced.
- Full portfolio live acceptance is now reported complete by the operator. Detailed feature-level evidence is distinct from the recorded teardown logs.
- Do not redeploy solely to reproduce cleanup evidence without a separate authorized test and budget.
