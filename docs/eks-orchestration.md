# Private EKS orchestration

The root stack provisions a dedicated private EC2 bootstrap host with its own EKS cluster administrator access entry. Jenkins retains namespace access. The host installs tools and runs the existing ALB controller, Metrics Server, namespace and RBAC installers. The quota preflight includes three worker-sized instances (two nodes and one bootstrap host) plus Jenkins.

The bootstrap success marker is written only after add-on readiness checks. EC2 creation does not wait for cloud-init: Terraform SSM readiness gates wait for add-on and monitoring success markers and fail on a bootstrap failure marker. The host retains cluster administrator access for future monitoring and cleanup orchestration; restrict SSM access and do not run untrusted code on it. No live deployment has been performed. Verify chart compatibility, compressed user-data size, SSM readiness and resource capacity before deployment. The extra instance incurs costs and uses regional quota.

Bootstrap assets are Terraform-managed private S3 objects keyed by SHA-256. The instance downloads them with scoped IAM permissions and verifies checksums before executing scripts. Active assets are excluded from log expiration. CI renders and measures compressed user data using offline fixtures; live AWS behavior still requires validation.
