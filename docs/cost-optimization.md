# Optional cost optimization

Run terraform plan or terraform apply from the root. Enter enable_cost_optimization=true, daily_budget_usd=3, monthly_budget_usd=20 (examples), and a valid notification_email. To disable, enter false and 0 for both amounts. Jenkins notifications may be independently disabled; cost alerts still require a valid email. Confirm the separate cost SNS subscription.

Budgets monitor account-level costs, not just this project. They reset daily/monthly and send actual spending alerts at 50%, 80%, 100% thresholds. They are not hard spending limits and billing updates are delayed. Cost Explorer reports prior UTC-day unblended costs for the current account across regions; figures can be estimated or incomplete. Cost Explorer must be activated and billing permissions granted. Cost Explorer API requests, reports and automation can themselves incur charges.

The account permits only one AWS services anomaly monitor. If one already exists, supply its ARN via the optional existing_cost_anomaly_monitor_arn input before planning; do not delete an unrelated monitor. The module creates a separate immediate SNS subscription with an absolute anomaly threshold equal to the daily budget. Existing shared monitor ownership is preserved. Review account support, billing access and monitor availability before applying.

EventBridge invokes a read-only Lambda hourly for resource candidates and daily at 12:00 UTC for billing and email summary. Reports are encrypted in the existing project log bucket under cost/ and follow log_retention_days. Audit scope is the dedicated deployment VPC for running instances and load balancers, and regional project-tagged unattached volumes and EIPs (which can include older deployments). Low CPU and empty target groups are review candidates, not proof of waste. No automatic resource mutations. No post-destruction scheduled audit is possible once this stack is removed; verify residual resources independently. Cost reports are deleted with the archive if approved, so export needed evidence first.

For testing, invoke the Lambda manually from the console with {"mode":"hourly"} or {"mode":"daily"}. Check CloudWatch logs, S3 JSON and the confirmed SNS inbox. Errors are explicit, not interpreted as zero spend. The daily report may not be available immediately after Cost Explorer activation. Reuse the original interactive inputs for preparation and destruction; the guard still refuses unrelated changes. Schedules are removed during final Terraform destruction before the Lambda and archive; in-flight delivery can require a retry.

The checked-in ZIP is a deterministic single-file uncompressed Lambda package; CI verifies it contains exactly the current Python source. No additional Terraform provider or local build command is required.

Live AWS budgets, anomaly alerts and delivery still require acceptance testing.

## Existing monitor recovery

If AWS reports a dimensional monitor limit, do not delete an account monitor. Obtain the existing AWS Services monitor ARN from Cost Management or `python scripts/discover-anomaly-monitor.py` with authorized SDK credentials. Set the optional `TF_VAR_existing_cost_anomaly_monitor_arn` process environment variable to that ARN before planning and applying. Keep this value for subsequent plans and cleanup. The shared monitor remains unmanaged by this stack. If the failed creation left a monitor in Terraform state, stop and inspect before changing configuration. Never import or delete a shared monitor merely to resolve a limit. SNS policies use explicit topic-supported actions, not sns:*.

Keep account discovery helpers separate from content-addressed bootstrap assets to avoid replacing live EC2 instances during billing-policy repairs.
