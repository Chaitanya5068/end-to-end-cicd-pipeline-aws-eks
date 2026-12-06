# Private EKS connectivity

The root deployment uses a private Kubernetes API. Use the dedicated bootstrap instance through the AWS console Session Manager; Jenkins retains namespace-scoped deployment access. See [AWS console access](secure-browser-access.md) and [EKS orchestration](eks-orchestration.md).

The older Windows tunnel helpers are retained solely for legacy recovery, not the supported automated deployment workflow. They read the legacy environment state and require local AWS CLI, Session Manager plugin and Kubernetes tools. Do not use them against the automated root stack.
