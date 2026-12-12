# Disaster recovery

## Default deployment

DR is enabled by default without extra required Terraform inputs. A deployment-specific AWS Backup vault and service role protect only the encrypted Jenkins root EBS volume, daily at 02:00 UTC (07:30 IST), with a 60-minute start window, 180-minute completion window and seven-day retention. AWS Backup's managed backup service role policy is used; resource assignment is exact rather than account-wide. Snapshots are crash-consistent, not application-consistent. Jenkins home and its secrets are included on the root disk; restrict recovery access. Stateless EKS workloads and configuration are rebuilt from reviewed Git and Terraform; no full EKS backup or worker disk backups are configured. Monitoring data is ephemeral. Cross-region copies are disabled.

After each verified application deployment Jenkins archives the exact Docker image as a compressed tar and writes a manifest with full Git SHA, original ECR digest, archive SHA-256 and size. The archive is encrypted in the workload log bucket under recovery/releases/ with seven-day lifecycle. An archive failure makes the build unstable. This adds storage, CPU and upload time; no additional registry is provisioned. A backup of the image does not replace a security scan when restoring it. If notifications are enabled, a separate SNS subscription receives owned-vault backup/restore job completion events; confirm the subscription. External vault notification policy is not modified.

## State checkpoint (explicit operator action)

Root state stays local; it cannot be automatically copied by a cloud Lambda that cannot access the workstation. Do not migrate the existing root state automatically. Use an independently managed versioned, private encrypted S3 bucket (for example the existing protected Terraform bootstrap bucket after checking authorization). Run with no Terraform operations in progress and authorized SDK credentials in the local environment; no AWS CLI or credentials in arguments. The recovery tool validates STS identity, deployment outputs, bucket ownership, versioning and encryption, uploads a versioned checkpoint and verifies its readback hash. It does not set a lifecycle policy on the shared bucket; review retention separately.

    python scripts/recovery.py --region REGION --account ACCOUNT --deployment ID checkpoint --bucket PROTECTED_BUCKET

Record the returned key and version securely. Repeat after each successful apply and before destruction. To retrieve a checkpoint for review (never overwrites active state):

    python scripts/recovery.py --region REGION --account ACCOUNT --deployment ID restore-state --bucket PROTECTED_BUCKET --key KEY --version VERSION --destination recovered.tfstate

Use a restricted local directory; Windows permissions are inherited from that directory. Terraform state may contain secrets or sensitive attributes despite ephemeral runtime credentials. Never commit it, share it, or blindly push old state over live state. Review lineage, serial, AWS inventory and original configuration with an authorized operator. If migrating to S3 native locking later, use a reviewed backend configuration and terraform init -migrate-state separately; do not mix the legacy state and root state key.

## Recovery and testing

Verify AWS Backup job status and recovery point resource ARN, encryption and creation time in the console. A short-lived deployment may finish before its first scheduled backup; start an authorized on-demand EBS backup in the exact vault using the plan role if required. Verify the job completed. To test restoration, use AWS Backup console to restore the exact EBS recovery point to an isolated volume in the target AZ; review costs and permissions, attach only to an isolated authorized recovery host, mount read-only and inspect expected Jenkins files and ownership. Do not start a cloned Jenkins instance against a live pipeline. Use a reviewed configuration restore, rotate exposed secrets as necessary, and remove the temporary test volume after explicit approval. The tool does not launch a restore or modify running resources.

Retrieve a release archive from the original bucket or an authorized retained copy preserving both object keys:

    python scripts/recovery.py --region REGION --account ACCOUNT --deployment ID download-release --bucket BUCKET --tag TAG --destination recovered-image.tar.gz

The tool checks identity, size and hash, refuses overwrite, and removes a failed download. On an authorized recovery host with Docker, inspect and load the archive, re-tag for the new deployment ECR, scan again and use the reviewed Jenkins deployment and smoke-test workflow. A new deployment can alternatively rebuild from the recorded Git commit; rebuilds may differ when dependencies or base images change. Kubernetes desired configuration comes from Git, not unreviewed live secrets or cluster dumps.

Record start/end timestamps, last usable backup and observed restore/rebuild duration. Targets are RPO 24h and RTO 60 minutes, not guaranteed; backup windows and failures can exceed them. State checkpoint RPO depends on operator execution. CI tests only offline logic, not actual AWS restoration.

## Live recovery acceptance status

On 12 December 2026 the project operator confirmed completion of the backup and disaster recovery testing phase, along with the other live acceptance phases. This is operator-confirmed recovery acceptance, not independent verification of individual AWS Backup job records, image restore logs or Terraform state recovery. Exact restored artifacts, job identifiers, observed RTO/RPO and recovery costs have not been supplied for this documentation update. The implemented recovery procedures remain operator-led and their scope is unchanged. See [validation](validation.md).

## Destruction and retention

Default deployment-owned vault uses force_destroy=false. Guarded preparation removes its selection, then the final guard checks for active jobs and refuses a nonempty owned vault before destructive apply. Keep the vault and backup role until points expire, or explicitly approve deletion of the exact points after verification/export. This can delay complete teardown. Never remove the role first: AWS Backup needs its original role for recovery point lifecycle.

For backups that must survive workload destruction, configure optional retained_backup_vault_name and retained_backup_role_arn **before** deployment, using an independently managed same-account same-region vault and persistent service role. They remain outside the root state; confirm their permissions and retention independently. Existing root vaults are not automatically migrated. External vault notification settings are untouched. The guard still refuses active jobs for the protected volume. Export required image/manifest pairs and reports to approved persistent storage before deleting the workload archive. No retained storage is free by assumption; inspect charges and expired points. The existing state bootstrap bucket remains separate and protected.

Disable DR for a fresh disposable test only by optional noninteractive override enable_disaster_recovery=false. Do not change DR configuration during cleanup. No force deletion of backup points, no automatic restore, no cross-region failover, and no automatic remote-state migration.

## Cost-conscious final validation

Run `python scripts/final-check.py` with existing authorized SDK credentials from the deployed root before preparation. It verifies EKS monitoring, public application health and current release identity, ECR digest, S3 archive metadata and backup inventory. It does not launch backup/restore jobs or modify cloud resources. The final destruction guard still rechecks backup safety after preparation. A partial teardown with a surviving owned vault or backup role now requires recovery mode and verifies that the plan is absent and the vault is empty. Backup API pagination is handled even when an SDK paginator model is unavailable. Permission errors fail closed; do not bypass safeguards. Preserve required archives/reports outside the destructible bucket and explicitly decide whether an EBS recovery point is necessary before teardown.

Historical phase 28.5.9 acceptance limitation: three bounded load tests kept two balanced Ready replicas, 238/238 sampled health checks succeeded and cleanup was verified. The final test generated 202,470 requests in 300 seconds, zero recorded errors, mean latency 0.55 ms and approximately 900 requests/sec at peak configured stage. HPA CPU never reached 70%; actual automatic scale-up/down and worker failover were not exercised. At that stage no further traffic test was required for the cost-conscious portfolio scope. Full EBS restore, full current release archive restore and state restore were not established by those metadata checks. The later operator-reported completion is documented above; it does not change the results of this historical run.
