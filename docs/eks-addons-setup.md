# EKS Add-ons Setup

## Project

End-to-End CI/CD Pipeline on AWS EKS

## Configuration

| Component | Value |
|---|---|
| AWS Region | us-east-1 |
| EKS Cluster | devops-eks-cluster |
| Kubernetes Version | 1.36 |
| ALB Controller | v3.7.0 |
| ALB Helm Chart | 3.7.0 |
| Metrics Server | 0.9.0 |
| Metrics Server Helm Chart | 3.14.0 |
| Application Namespace | devops |
| Load Balancer | devops-app-alb |
| Target Type | IP |
| HPA Minimum Replicas | 2 |
| HPA Maximum Replicas | 6 |
| HPA CPU Target | 70% |

## Architecture

Internet Users
    -> Application Load Balancer
    -> Java Application Pods

AWS Load Balancer Controller
    -> Ingress and TargetGroupBinding reconciliation

Metrics Server
    -> Kubernetes Metrics API
    -> Horizontal Pod Autoscaler

## Prerequisites

- Terraform infrastructure successfully provisioned.
- EKS managed worker nodes are Ready.
- AWS CLI, kubectl and Helm are installed.
- Administrator Kubernetes context is configured.
- Private EKS API endpoint is reachable.
- Controller IAM role and OIDC provider are available.
- Jenkins EC2 bootstrap completed successfully.

## Administrator Access

The EKS API endpoint is private.

Use an authorized administrator context with private
network connectivity to the EKS API.

The Jenkins IAM role must not receive cluster-admin
permissions.

Administrator connectivity must be established separately
during infrastructure provisioning.

Do not copy permanent AWS access keys to EC2.

## Retrieve Terraform Outputs

From the Terraform DEV environment:

    terraform output -raw vpc_id
    terraform output -raw alb_controller_role_arn
    terraform output -raw eks_cluster_name

Supply the VPC ID and controller role ARN to the
installation script.

## Install EKS Add-ons

Run from an authorized Linux administration environment
with the correct Kubernetes context.

    bash scripts/install-eks-addons.sh VPC_ID ALB_ROLE_ARN

The installation script configures:

- AWS Load Balancer Controller.
- IAM Roles for Service Accounts (IRSA).
- ALB IngressClass.
- Metrics Server.
- Application namespace.
- Pod readiness gate injection.
- Namespace-scoped Jenkins RBAC.

## Verify Controller

    kubectl get deployment aws-load-balancer-controller -n kube-system
    kubectl get pods -n kube-system
    kubectl get ingressclass alb
    kubectl get crd targetgroupbindings.elbv2.k8s.aws

## Verify Metrics Server

    kubectl get deployment metrics-server -n kube-system
    kubectl get apiservice v1beta1.metrics.k8s.io
    kubectl top nodes
    kubectl top pods -n devops

## Jenkins Permissions

The Jenkins EKS access entry uses the Kubernetes group:

    devops-jenkins

The namespace-scoped Role and RoleBinding explicitly grant
the Jenkins group application deployment permissions for:

- Deployments and ReplicaSets.
- Services and ConfigMaps.
- Pods, logs, events and port forwarding.
- Ingress resources.
- Horizontal Pod Autoscalers.
- Pod Disruption Budgets.
- TargetGroupBindings (read-only).

The custom Role contains no wildcard permissions.

The existing AmazonEKSEditPolicy remains associated with
the Jenkins EKS access entry. Effective permissions are
additive and require runtime authorization testing.

Verify effective permissions using the Jenkins identity:

    kubectl auth can-i create deployments -n devops
    kubectl auth can-i patch deployments -n devops
    kubectl auth can-i list targetgroupbindings.elbv2.k8s.aws -n devops
    kubectl auth can-i create pods/portforward -n devops
    kubectl auth can-i create horizontalpodautoscalers -n devops
    kubectl auth can-i create poddisruptionbudgets -n devops

## Deployment Ordering

1. Apply ConfigMap and Service.
2. Apply ALB Ingress.
3. Wait for TargetGroupBinding.
4. Apply rendered application manifests.
5. Wait for deployment rollout.
6. Execute internal smoke tests.
7. Execute public ALB verification.

This ordering allows the controller to inject pod
readiness gates during application pod creation.

## Verify Application

Supply the expected deployed application version:

    bash scripts/verify-alb.sh EXPECTED_VERSION

The verification script checks:

- ALB hostname availability.
- Application health endpoint.
- Application information endpoint.
- Expected application version.
- Environment and AWS region.
- Application homepage availability.
- Five consecutive successful verification cycles.

Failed verification triggers the existing Jenkins rollback
handling when a previous deployment revision is available.

Retry limits are attempt-based. Successful responses do not
prove that every registered ALB target is healthy.

## HPA Load Testing

Run against the internal application Service:

    bash scripts/load-test.sh 300 10

Arguments:

- Duration: 30 to 600 seconds.
- Concurrent workers: 1 to 30.

Monitor application replicas:

    kubectl get hpa -n devops -w

The load generator is temporary and automatically
removed when the script exits.

Scaling is dependent on actual CPU utilization,
metrics availability and worker-node capacity.

## Troubleshooting

### Controller failure

    kubectl logs deployment/aws-load-balancer-controller -n kube-system
    kubectl get events -n kube-system --sort-by=.lastTimestamp

Check IAM permissions, OIDC trust, subnet tags,
webhook connectivity and AWS API connectivity.

### ALB provisioning failure

    kubectl describe ingress devops-java-app-ingress -n devops
    kubectl get targetgroupbindings -n devops

Check available subnet IP addresses, AWS quotas,
security groups and controller reconciliation errors.

### Metrics unavailable

    kubectl logs deployment/metrics-server -n kube-system
    kubectl describe apiservice v1beta1.metrics.k8s.io

Check kubelet connectivity and certificate validation.

Do not disable TLS verification as a default workaround.

### Application rollout failure

    kubectl get pods -n devops
    kubectl describe deployment devops-java-app -n devops
    kubectl get events -n devops --sort-by=.lastTimestamp

Check image availability, readiness gates, health probes
and available worker-node resources.

## Cleanup

1. Stop Jenkins builds and load tests.
2. Delete the application Ingress.
3. Wait for ALB and associated target groups to be deleted.
4. Remove remaining application resources.
5. Remove monitoring components if installed.
6. Uninstall the add-ons.
7. Empty the ECR repository if required.
8. Destroy Terraform-managed DEV infrastructure.
9. Retain the protected Terraform state bucket.

Delete the Ingress before uninstalling the controller.

## Limitations

- HTTP is used for this demonstration. Production
  deployments require HTTPS and an appropriate certificate.
- The cluster uses a single NAT Gateway.
- HPA scales pods, not EC2 worker nodes.
- Cluster Autoscaler is not currently configured.
- Pod topology spreading is preferred, not guaranteed.
- Helm compatibility and live IRSA authentication
  require integration testing.
- Load testing does not guarantee that scaling occurs.
- ALB verification does not inspect every target.
- Helm upgrades may require separate CRD updates.

## Pre-deployment Hardening

### AWS Load Balancer Controller

- Two controller replicas.
- Pod readiness gate injection enabled.
- Service mutator webhook disabled.
- Unused Gateway API feature gates disabled.
- Global Accelerator controller disabled.
- IRSA service account annotation verification.

Gateway API runtime dependencies must be confirmed
during platform installation.

### Metrics Server

- Two replicas.
- Pod Disruption Budget with minAvailable set to one.
- Duplicate startup arguments removed.
- Kubelet certificate verification retained.
- Metrics collection interval of 15 seconds.

### Secure EKS Connectivity

The installation script verifies:

- EKS cluster ACTIVE status.
- Expected VPC ID.
- Private-only API endpoint configuration.
- Kubernetes endpoint identity.
- Certificate authority data.
- TLS server hostname.
- IRSA role annotation.

Direct private connectivity and the configured SSM
tunnel are supported.

See docs/private-eks-connectivity.md for administrator
connection instructions.

## Validation Status

Local Bash syntax, YAML parsing, Helm configuration
checks and Terraform configuration validation have passed.

The pre-deployment Terraform plan contains:

- 50 resources to create.
- 0 resources to update.
- 0 resources to destroy.

Jenkins EC2 user data occupies 15489 of 16384 bytes.

Live controller startup, IRSA authentication, Jenkins
authorization, ALB target registration, autoscaling,
rolling deployments and rollback testing remain pending.
