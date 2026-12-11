# Pod scaling and availability

The application retains HPA minimum 2, maximum 6, CPU target 70%, 300-second downscale stabilization, and rolling updates with maxSurge 1/maxUnavailable 0. PDB minAvailable 1 already exists and is retained. It protects voluntary evictions, not arbitrary failures. Hostname spread is now a hard maxSkew 1 constraint with node affinity and taints honored; zone spread remains preferred. Both constraints use matchLabelKeys: pod-template-hash so older ReplicaSets do not affect new revision placement during a rolling update. No minDomains is set so a single eligible node can still host replacements if capacity permits. Hard spread can leave pods pending if the less-loaded node lacks capacity; no guarantee of six replicas or zero downtime. Existing pods are not moved until rollout. No node capacity or IAM changes.

Jenkins polls the feature branch and deploys the new manifest via its existing pipeline. Verify that the intended commit actually deployed and the build succeeded before testing. From the local initialized root with authorized Boto3 credentials:

```powershell
python scripts/pod-ha.py --commit (git rev-parse --short=12 HEAD)
```

The read-only check verifies the deployed image prefix, two Ready schedulable nodes, balanced Ready replicas, converged rollout, HPA configuration/metrics and PDB health. It uses the existing verified SSM context, no local kubectl. It also checks revision-aware hostname spread and prints compact per-node allocatable/requested CPU and memory, pod slots, hostname/zone labels, taints, pressure, and per-pod revision and scheduling conditions. Resource estimates are diagnostic, not an exact scheduler simulation. Existing bootstrap administrator access is used for read-only cluster-wide pod inventory; no new IAM or RBAC is introduced. It does not prove scale-up, scale-down or failover. If placement still fails, inspect the diagnostics before changing resources or restarting pods.

For a controlled load test use the private bootstrap host with an authorized checkout of this revision (the load script is not a bootstrap asset). Set AWS_REGION and EKS_CLUSTER to the verified values; use the verified kubeconfig. Run bash scripts/load-test.sh 300 10, observe HPA and pod distribution, then allow at least 300 seconds of stabilization plus reconciliation for scale-down. Increase only within the existing bounded limits if necessary and stop if service health degrades. The lightweight endpoint may not generate enough CPU; report insufficient load rather than claim scaling. No node drain or deletion is needed for this test. Do not run concurrently with Jenkins rollout or teardown. Actual scaling and recovery remain separate live acceptance tests.

No Terraform apply is needed for application manifest changes. The existing bootstrap asset list and instance user data are untouched.
