# Private EKS connectivity

The root deployment uses a private Kubernetes API. Use the dedicated bootstrap instance through the AWS console Session Manager; Jenkins retains namespace-scoped deployment access. See [AWS console access](secure-browser-access.md) and [EKS orchestration](eks-orchestration.md).

The old Windows tunnel helpers have been retired. No local AWS CLI or tunnel plugin is required for browser-shell administration. Private HTTP dashboards are available through the separate authenticated dashboard launcher. For automatic read-only context and monitoring verification see [Automatic EKS context verification](eks-context.md). For an existing legacy deployment, preserve its exact checkout and state; do not use the root stack to manage it.
