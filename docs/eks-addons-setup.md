# EKS add-ons

The root stack installs add-ons automatically from the dedicated private bootstrap host. No local Kubernetes tools or manually created tunnel are required. See [EKS orchestration](eks-orchestration.md) and [AWS console access](secure-browser-access.md).

The installer verifies cluster identity, private endpoint, certificate authority, TLS and worker readiness. It installs the AWS Load Balancer Controller and Metrics Server using pinned Helm chart versions, verifies controller IRSA and metrics availability, and creates the devops namespace and Jenkins namespace-scoped RBAC. Terraform waits for readiness before monitoring and the first build.

The ALB controller reconciles application ingress and target groups. Keep the controller and IAM role available until the ingress and AWS resources are deleted. Use the [safe destruction procedure](safe-destruction.md), not manual controller removal.

Authorized administrators can inspect the live cluster from the bootstrap host through Session Manager:

    sudo env KUBECONFIG=/root/.kube/config kubectl get nodes
    sudo env KUBECONFIG=/root/.kube/config kubectl -n kube-system get deployments
    sudo env KUBECONFIG=/root/.kube/config kubectl -n devops get ingress,pods,hpa

Live controller compatibility, load balancing, metrics and scaling remain unverified.
