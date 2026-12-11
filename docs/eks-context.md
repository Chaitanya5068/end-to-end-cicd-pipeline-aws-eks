# Automatic EKS context verification

From the initialized project root, use an authorized Boto3 credential environment (the deployment launcher does not persist its keys):

```powershell
python scripts/eks-context.py
python scripts/eks-context.py monitoring
```

The first command verifies context; the second also invokes the installed monitoring verification. No cluster name or region arguments, AWS CLI, SSH, local kubectl or local tunnel are required. Terraform named outputs identify the intended account, deployment, cluster ARN and bootstrap instance. STS and EKS DescribeCluster validate live identity, ACTIVE status and private-only connectivity. SSM invokes only fixed existing scripts on the designated bootstrap instance with explicit discovered region/cluster and root kubeconfig. Existing checks validate the endpoint, CA, TLS server identity and API reachability. Monitoring mode uses temporary loopback port-forwards cleaned up by the existing script; it does not deploy workloads.

Permissions: existing authorized sts:GetCallerIdentity, eks:DescribeCluster, ssm:SendCommand, ssm:GetCommandInvocation and ssm:CancelCommand. No IAM policy changes are made. API access failures are reported, not bypassed. Operations are bounded; cancellation is attempted on timeout or interruption. A successful SSM status alone is insufficient: expected verification markers must be present. SSM output truncation can cause a conservative failure; inspect the invocation if evidence is incomplete.

This local helper deliberately does not modify the content-addressed bootstrap assets, Jenkins pipeline or Terraform infrastructure. Internal bootstrap defaults remain unchanged; this operator entry point supplies the correct values explicitly. No live acceptance test is implied by offline CI.
