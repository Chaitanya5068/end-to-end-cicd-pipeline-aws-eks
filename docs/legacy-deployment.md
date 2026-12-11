# Retired legacy deployment reference

The older `terraform/environments/dev` and `terraform/bootstrap` configurations are retained for state recovery and offline validation only. New deployments must use the [automated root runbook](deployment.md). The old CLI-dependent provisioning and Windows tunnel procedures are retired. They remain available in Git history at commit `877a84c59611ed6c348d60bc040d97d53213f5e2` for historical recovery context, not as current instructions.

For an existing legacy deployment, preserve its original reviewed checkout, Terraform state, backend configuration, variable files and provider lock files. Never initialize a fresh backend, regenerate deployment identity, apply root-stack state or delete the separate state bucket to recover existing resources. Use authorized AWS console inspection and the original deployment configuration to plan recovery; do not apply an unreviewed plan. No new legacy deployment is supported.
