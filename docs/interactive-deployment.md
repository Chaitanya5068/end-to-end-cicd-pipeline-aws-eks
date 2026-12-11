# Interactive local deployment

The root Terraform stack supports its original native commands. The optional local Python launcher makes only the input experience easier: two sections, masked AWS keys, visible email, validated inputs and one configuration confirmation. Terraform still displays its real execution plan and requires its own apply approval.

From the initialized root, using the existing Python virtual environment and Boto3:

```powershell
python scripts/deploy.py plan
python scripts/deploy.py apply
```

Use the same region, IAM user, notification email, budget amounts, and optional Terraform settings as the original deployment. The region has a suggested default. All yes/no choices require explicit input, and budget examples [ex; 5] and [ex; 20] are examples only, not defaults. Blank answers are rejected for these fields. The launcher does not change default cluster autoscaler, HPA, disaster recovery, network or instance configuration. The existing anomaly monitor environment variable must still be supplied for a deployment using a shared monitor; automated discovery is a separate phase.

Keys are entered via protected terminal input, never printed except the access key's last four characters. STS verifies the dedicated IAM user and EC2 verifies the enabled region before planning. Existing local state outputs constrain the account and region. Email is visible in the local terminal, but remains sensitive in Terraform. Do not share terminal recordings containing private email. The launcher uses runtime child environment variables, does not write credentials to files, and does not export them to the parent shell. Use separate authorized credentials in your shell for the dashboard launcher. Terraform state and plan files may still contain other sensitive configuration.

Only the existing root local backend and default workspace are supported. Automatic variable files, custom endpoint overrides, Terraform debug flags and injected CLI flags are refused to prevent silent overrides. Optional existing TF_VAR settings remain in effect; do not supply unreviewed overrides. Native Terraform remains available for advanced operations and existing guarded teardown/recovery. The launcher forces normal deployment mode and cannot replace the guarded destroy commands.

The plan command is read-only and does not save a plan. Apply generates its own fresh plan and requires native Terraform approval. Review all resource actions before entering yes. No automatic approval, targeting, hidden diagnostic filtering, or new AWS resources are introduced. SNS confirmation automation and anomaly monitor discovery are later phases. No live AWS test is claimed by offline CI.
