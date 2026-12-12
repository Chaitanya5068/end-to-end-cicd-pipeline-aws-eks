# Optional cost optimization

Run terraform plan or terraform apply from the root. Enter enable_cost_optimization=true, daily_budget_usd=3, monthly_budget_usd=20 (examples), and a valid notification_email. To disable, enter false and 0 for both amounts. Jenkins notifications may be independently disabled; cost alerts still require a valid email. Confirm the separate cost SNS subscription.

Budgets monitor account-level costs, not just this project. They reset daily/monthly and send actual spending alerts at 50%, 80%, 100% thresholds. They are not hard spending limits and billing updates are delayed. Cost Explorer reports prior UTC-day unblended costs for the current account across regions; figures can be estimated or incomplete. Cost Explorer must be activated and billing permissions granted. Cost Explorer API requests, reports and automation can themselves incur charges.

Cost anomaly detection is not managed by this project. No anomaly monitor discovery or ARN input is required. Existing account-level monitors remain independent. Budget alerts and resource auditing do not detect all unusual spending below configured thresholds.

EventBridge invokes a read-only Lambda hourly for resource candidates and daily at 12:00 UTC for billing and email summary. Reports are encrypted in the existing project log bucket under cost/ and follow log_retention_days. Audit scope is the dedicated deployment VPC for running instances and load balancers, and regional project-tagged unattached volumes and EIPs (which can include older deployments). Low CPU and empty target groups are review candidates, not proof of waste. No automatic resource mutations. No post-destruction scheduled audit is possible once this stack is removed; verify residual resources independently. Cost reports are deleted with the archive if approved, so export needed evidence first.

For testing, invoke the Lambda manually from the console with {"mode":"hourly"} or {"mode":"daily"}. Check CloudWatch logs, S3 JSON and the confirmed SNS inbox. Errors are explicit, not interpreted as zero spend. The daily report may not be available immediately after Cost Explorer activation. Reuse the original interactive inputs for preparation and destruction; the guard still refuses unrelated changes. Schedules are removed during final Terraform destruction before the Lambda and archive; in-flight delivery can require a retry.

The checked-in ZIP is a deterministic single-file uncompressed Lambda package; CI verifies it contains exactly the current Python source. No additional Terraform provider or local build command is required.

The project operator reported completion of the live notifications and cost-audit acceptance phase on 12 December 2026. Individual AWS Budgets threshold delivery receipts and actual billed amounts or savings have not been independently reviewed. See [validation](validation.md) and [cleanup and cost report](cleanup-report.md).

## Migration from the previous anomaly integration

Before planning, run `terraform state list`. If it includes an `aws_ce_anomaly_monitor` address, stop: an owned or imported monitor needs separate ownership review. Do not approve its deletion. Never import, delete or detach a shared account monitor as a workaround.

For the existing shared-monitor deployment, expect only deletion of `module.cost_optimization[0].aws_ce_anomaly_subscription.alerts` and an in-place update of `module.cost_optimization[0].aws_sns_topic_policy.cost` removing the obsolete anomaly publisher. Review the full plan; reject all other changes. The external monitor is not managed by Terraform. The one-time migration may still require anomaly subscription read/delete permissions. If access is denied, stop and obtain authorized assistance; do not bypass refresh or remove state to hide an orphaned subscription.

Remove the obsolete `TF_VAR_existing_cost_anomaly_monitor_arn` process environment variable if present. After migration, rerun a normal plan and require no changes before guarded teardown. Fresh deployments do not need anomaly permissions. No changes to Lambda audit code, schedules or budget thresholds are required.
