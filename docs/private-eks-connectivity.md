# Secure Private EKS Connectivity

## Overview

The Amazon EKS cluster uses a private Kubernetes API endpoint.
Public endpoint access is disabled.

Administrators connect from Windows using AWS Systems Manager
remote host port forwarding through the Jenkins EC2 instance.

## Architecture

Windows PowerShell
    -> AWS Systems Manager
    -> Jenkins EC2 instance
    -> Private EKS API endpoint

## Prerequisites

- AWS CLI configured for us-east-1
- Terraform initialized
- AWS Session Manager plugin
- kubectl v1.36.7
- Helm v3.22.1
- Git Bash
- Deployed Jenkins EC2 instance
- Online SSM agent
- Active Amazon EKS cluster
- Authorized administrator IAM identity

## Connect to EKS

After infrastructure deployment, open two PowerShell terminals.

### Terminal 1

Run:

    .\scripts\connect-eks.ps1

Keep this terminal open while accessing Kubernetes.

The script retrieves Terraform outputs, verifies the cluster
configuration, generates a dedicated kubeconfig and starts
an SSM tunnel on local port 16443.

### Terminal 2

Run:

    . .\scripts\use-eks-context.ps1

Verify access:

    kubectl get nodes
    kubectl get namespaces
    kubectl get pods -A
    kubectl auth can-i create clusterroles

## Security Controls

- Private EKS API endpoint
- No inbound SSH access required
- SSM encrypted port forwarding
- TLS certificate verification
- AWS EKS certificate authority validation
- Dedicated project kubeconfig
- Kubeconfig excluded from Git
- Namespace-scoped Jenkins deployment permissions
- Separate administrator access
- No static AWS credentials copied to Jenkins

## Kubeconfig

The generated configuration is stored at:

    .kube/eks-admin-config

Local Kubernetes API endpoint:

    https://127.0.0.1:16443

The original EKS endpoint hostname is retained as the
TLS server name for certificate verification.

## Dashboard Access

After platform installation, Kubernetes port forwarding
can be used to access Grafana, Prometheus and Alertmanager.

Jenkins and SonarQube use separate SSM port forwarding sessions.

## Troubleshooting

If the SSM connection fails:

1. Verify AWS authentication.
2. Verify Jenkins EC2 is running.
3. Verify the SSM agent is online.
4. Verify the IAM identity has SSM session permissions.
5. Verify local port 16443 is available.
6. Verify the EKS cluster is ACTIVE.
7. Verify the EKS security group allows HTTPS from Jenkins.

Do not disable TLS verification to resolve connectivity issues.

## Disconnect

Press Ctrl+C in the SSM tunnel terminal.

Remove the project kubeconfig environment variable if required:

    Remove-Item Env:KUBECONFIG

## Validation Status

PowerShell syntax and Bash syntax have been validated locally.
Live connectivity, IAM authorization and TLS authentication
will be tested after AWS infrastructure provisioning.
