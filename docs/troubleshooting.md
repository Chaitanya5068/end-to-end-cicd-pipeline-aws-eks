# Troubleshooting runbook

These are code-derived diagnostic paths. Earlier live attempts encountered monitoring readiness, Trivy and S3 cleanup errors; the updated implementation requires fresh live verification.

## Start here

Keep the original state and checkout. Record the failing resource or pipeline stage, exact time, deployment ID and region. Do not publish secrets, full state, saved plans or unredacted logs. Verify account and region in the console before investigating.

| Symptom | Inspect | Response |
|---|---|---|
| Provider account mismatch | Intended account and runtime credentials | Use credentials for the original deployment account; if the optional account restriction is set, verify it before retrying |
| Preflight rejects EC2 capacity | Instance offerings, eligibility and current quota usage | Review account restrictions and capacity; do not bypass checks |
| EKS version or add-on rejected | EKS console and compatible versions | Review supported versions and test changes in CI |
| EC2 exists but SSM not online | Instance profile, SSM agent, outbound routing and instance health | Correct connectivity or permissions before retry |
| Bootstrap readiness fails | cloud-init logs, success/failure markers | Diagnose the failed installation step; do not recreate instances blindly |
| Jenkins initial build fails | SSM execution and Jenkins build log | Fix the actual failure; use reviewed recovery procedure |
| SonarQube gate fails | Quality gate conditions, analysis and webhook | Fix code/security findings or configuration; never skip the gate |
| Trivy scan fails | Archived report and affected image | Remediate findings; do not disable the scan |
| Pods fail rollout | Events, pod status, image pull, health probes, capacity | Correct scheduling, permissions, image or application |
| ALB does not become healthy | Ingress, TargetGroupBinding, target health, controller logs | Check IAM, subnet tags, S3 logging and service mapping |
| Monitoring checks fail | Helm release, service readiness, targets and alert rules | Inspect readiness and scheduling before retrying |
| Destruction preparation fails | SSM execution, ingress finalizers, ALB and storage | Keep controller and cluster available; preserve data |
| Maven Central HTTP 429 in CI | Dependency download error | Rerun validation; if persistent, review caching and bounded download retries, not application security downgrades |
| Firehose subscription unsupported | Account subscription and enable_firehose | Keep optional Firehose disabled unless supported |
| Final destroy fails | Exact Terraform error, state and remaining AWS resources | Stop, diagnose, preserve state; do not bypass guard |

## Cloud-side inspection

Use the [AWS console browser shell](secure-browser-access.md). These Linux commands run on the appropriate EC2 host, not on the local Windows machine.

Jenkins host:

```bash
sudo cloud-init status --long
sudo tail -n 100 /var/log/devops-bootstrap.log
sudo systemctl status jenkins
sudo docker ps --filter name=sonarqube
```

Private bootstrap host:

```bash
sudo cloud-init status --long
sudo tail -n 100 /var/log/eks-bootstrap.log
sudo env KUBECONFIG=/root/.kube/config kubectl get nodes
sudo env KUBECONFIG=/root/.kube/config kubectl -n devops get deployment,pods,svc,ingress,hpa
sudo env KUBECONFIG=/root/.kube/config kubectl -n devops get events
sudo env KUBECONFIG=/root/.kube/config kubectl -n monitoring get pods,svc
```

Review logs locally in the authorized session before sharing any excerpt. Do not read or print secret files. For scripts that validate EKS identity, supply the actual region and cluster name obtained from Terraform outputs, not a guessed default.

## Recovery boundaries

For Jenkins build recovery, see [Jenkins automation](jenkins-automation.md). A successful marker is not permission to submit another build. Retry a failed build only after the cause is fixed and no other build is queued or running.

For teardown, follow the [guarded two-stage procedure](safe-destruction.md). Do not force-remove Kubernetes finalizers, delete arbitrary AWS resources, remove Terraform state entries, or disable protection to get a green result. Partial deployment failures can require operator-led recovery; the normal full teardown guard is not a universal recovery mechanism.

## Known recovery limitations

Monitoring has a separate failure marker at /var/log/monitoring-bootstrap-failed. Bootstrap failures report their stage and exit code. For BucketNotEmpty, inspect the exact project archive and follow the documented recovery mode; do not run normal apply after partial destruction. The guard may refuse recovery when identity outputs are absent. Preserve state and use operator-led recovery in that case. Do not change the AMI revision or provider lock to force a retry.
