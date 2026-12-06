# Safe infrastructure destruction

This procedure applies only to the automated root stack. It does not destroy the legacy environment, remote state bootstrap bucket, backups or resources outside the deployment. No live execution has been verified.

## Stage 1: Prepare while EKS, Jenkins, controller, network and IAM remain available

Use the exact deployed checkout and state, authorized credentials for the original account, and original variables including expected_account_id (supply via TF_VAR_expected_account_id). Stop manual deployments and do not push new builds. Review and preserve any required logs and container images before authorizing deletion. An interrupted build may need inspection.

From the root, create a saved plan with `terraform plan -var="enable_infrastructure=true" -var="prepare_destroy=true" -var="delete_log_archive=true" -out=prepare-destroy.tfplan`. The last variable explicitly authorizes deleting the project log archive during final destruction; leave it false if logs must be retained. Never include the state bootstrap bucket. Review the plan and reject any unexpected replacement, new infrastructure or unrelated changes. Only then apply the saved preparation plan with `terraform apply prepare-destroy.tfplan`.

Preparation removes the normal deployment readiness associations so they do not restart verification after teardown. The SSM preparation associations stop and disable Jenkins, verify the private EKS endpoint and VPC, reject persistent volumes and unexpected ingress/external services, remove the application ingress, wait for the controller to remove all load balancers and target groups in this dedicated VPC, and uninstall monitoring and application namespaces. The ALB controller remains available throughout cleanup. Any failed check stops the preparation; inspect SSM command output and resolve the issue rather than bypassing checks. The preparation is disruptive and must not be used to test a running application.

Verify the successful SSM association in the AWS console and `terraform output destroy_prepared`. An output alone is not a live guarantee; do not resume builds, reapply normal deployment mode or modify the cluster after preparation. If preparation was interrupted, use the AWS console to inspect the exact instances and association executions. Do not run a direct destroy as a workaround.

## Stage 2: Review and destroy

Run `terraform plan -destroy -var="enable_infrastructure=true" -var="prepare_destroy=true" -var="delete_log_archive=true" -out=destroy.tfplan` with the same choices and original variables. Review before applying the saved plan with `terraform apply destroy.tfplan`. Terraform removes project resources, including ECR images (the root repository is configured for force deletion). If archive deletion was not authorized, the nonempty bucket deliberately blocks final deletion; preserve or export required data and resolve the remaining bucket separately. Log producers can deliver late; inspect any failed deletion and retry against the same state, never delete state to conceal resources.

This is a supported two-stage procedure, not a hard Terraform prohibition on direct destroy. Do not bypass stage 1. Failed or partial applies, missing bootstrap instances, or unexpected persistent storage require operator-led recovery while dependencies still exist. The cleanup does not delete arbitrary AWS load balancers, force-remove finalizers or erase volumes.

After destruction inspect Terraform state and the AWS console in the deployment region for project-tagged EC2 instances, EKS, ALBs/target groups, EBS volumes, NAT gateways, EIPs, VPC, Firehose, ECR, S3 and remaining log groups. Account-wide resources may be unrelated. Retain backups and the separate state bucket. Costs and late delivery require live verification.
