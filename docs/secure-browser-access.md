# Secure browser access

The default deployment exposes no administrative ingress. The public application ALB is not an administrative gateway. AWS Systems Manager console sessions provide browser-based shell access, not browser access to arbitrary HTTP services.

For direct browser access, use a separate HTTPS Application Load Balancer with a trusted ACM certificate covering five operator-controlled hostnames, an explicit operator IPv4 CIDR allowlist, and Cognito or OIDC authentication on every forwarding rule. Default listener action must deny requests. DNS records must resolve the five hostnames to the gateway. Do not use the ALB-generated hostname as a substitute for a matching certificate.

Jenkins and SonarQube must retain their own authentication. Grafana must retain its generated administrator secret. Prometheus and Alertmanager require gateway authentication. Backend security groups must allow only the gateway security group, and Kubernetes services must remain ClusterIP. SonarQube is currently loopback-only; monitoring services require a supervised private proxy. Do not expose these ports directly.

Required operator inputs before implementing the optional gateway: domain or delegated subdomain, DNS control, trusted ACM certificate (same region), identity provider configuration and operator CIDR. Do not put identity-provider client secrets or service passwords in Git or Terraform outputs. An ALB, public IPv4, DNS and identity services can incur charges; free-tier eligibility does not imply free operation. No gateway is provisioned by this document.

Until these inputs are supplied, use the AWS console Session Manager shell for administration. Direct web UI access remains unavailable without an approved gateway or a local tunnel.
