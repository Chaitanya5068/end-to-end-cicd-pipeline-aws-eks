# Prometheus and Grafana Monitoring

## Overview

The End-to-End CI/CD Pipeline on AWS EKS project uses
Prometheus and Grafana for application and Kubernetes
infrastructure observability.

The monitoring stack is deployed using Helm into a
dedicated Kubernetes namespace named monitoring.

## Technology Stack

| Component | Version |
|---|---|
| Amazon EKS | 1.36 |
| kube-prometheus-stack | 94.4.1 |
| Prometheus Operator | v0.95.2 |
| Prometheus | v3.16.0-distroless |
| Alertmanager | v0.35.1 |
| Application | Java 21 / Spring Boot |
| Metrics Integration | Micrometer / Spring Boot Actuator |

## Architecture

Java Application Pods
    |
    v
Spring Boot Actuator /actuator/prometheus
    |
    v
Kubernetes ServiceMonitor
    |
    v
Prometheus
    |
    +----> Grafana Dashboards
    |
    +----> Alertmanager

Node Exporter and Kube State Metrics provide
additional infrastructure metrics to Prometheus.

## Prerequisites

- AWS EKS cluster provisioned using Terraform.
- Worker nodes in Ready state.
- AWS Load Balancer Controller installed.
- Metrics Server installed.
- devops namespace created.
- Administrator Kubernetes context.
- Helm, kubectl, curl and Python 3 available.
- Network connectivity to the private EKS API.

Jenkins must not be granted permanent cluster-admin
permissions for monitoring installation.

Verify the intended AWS account, region and Kubernetes
context before executing installation or cleanup.

## Installation

From an authorized Bash environment:

    bash scripts/install-monitoring.sh

The installation script performs:

1. Kubernetes context and permission checks.
2. Monitoring namespace creation.
3. Helm repository configuration.
4. Pinned Helm chart validation.
5. Monitoring stack installation.
6. Monitoring CRD verification.
7. ServiceMonitor installation.
8. Grafana dashboard provisioning.
9. Custom PrometheusRule installation.

Install monitoring before running the first application
deployment if desired.

ApplicationUnavailable may fire until the Java
application is successfully deployed.

## Application Metrics

Spring Boot exposes metrics internally through:

    /actuator/prometheus

The ServiceMonitor discovers application endpoints
in the devops namespace.

Prometheus scrapes application metrics every 30 seconds.

Application metrics include:

- HTTP request throughput.
- HTTP response latency.
- HTTP 5xx error rate.
- JVM heap memory usage.
- JVM thread count.
- Application target availability.

## Grafana Dashboard

Dashboard name:

    DevOps Java Application Overview

Dashboard UID:

    devops-java-app-overview

The dashboard contains 12 panels:

1. Healthy application targets.
2. HTTP request rate.
3. P95 response latency.
4. HTTP 5xx error rate.
5. HTTP throughput by method.
6. P95 and P99 latency.
7. JVM heap memory usage.
8. JVM live threads.
9. Container CPU usage.
10. Container memory usage.
11. Deployment replica status.
12. HPA replica status.

The dashboard is provisioned using a Kubernetes ConfigMap.

The Prometheus datasource UID is prometheus.

## Alerting Rules

### Application Alerts

| Alert | Severity |
|---|---|
| ApplicationUnavailable | Critical |
| ApplicationHighErrorRate | Critical |
| ApplicationHighLatency | Warning |
| ApplicationHighHeapUsage | Warning |

### Infrastructure Alerts

| Alert | Severity |
|---|---|
| ApplicationHighCPU | Warning |
| ApplicationHighMemory | Warning |
| ApplicationReplicaMismatch | Warning |
| ApplicationPodCrashLooping | Critical |
| ApplicationHPAMaxReplicas | Warning |
| KubernetesNodeNotReady | Critical |

Prometheus evaluates these rules and forwards firing
alerts to Alertmanager.

External email, SNS and Slack notifications are not
configured in this demonstration environment.

## Accessing Monitoring Services

Monitoring services use private ClusterIP services.

Run these commands from an authorized Kubernetes
administration environment.

### Grafana

    kubectl port-forward -n monitoring service/monitoring-grafana 3000:80 --address 127.0.0.1

Open:

    http://localhost:3000

Default username:

    admin

Retrieve the generated password securely from the
Grafana Kubernetes Secret.

Do not commit or share the password.

### Prometheus

    kubectl port-forward -n monitoring service/monitoring-kube-prometheus-prometheus 9090:9090 --address 127.0.0.1

Open:

    http://localhost:9090

### Alertmanager

    kubectl port-forward -n monitoring service/monitoring-kube-prometheus-alertmanager 9093:9093 --address 127.0.0.1

Open:

    http://localhost:9093

If these commands run on a remote EC2 instance,
an additional secure tunnel is required to access
the interfaces from a local browser.

## Runtime Verification

After successful application deployment:

    bash scripts/verify-monitoring.sh

The verification script checks:

- Helm release status.
- Monitoring pods and services.
- Prometheus readiness.
- Grafana health.
- Alertmanager readiness.
- At least two healthy application scrape targets.
- All 10 custom alerting rules.

Grafana dashboard provisioning and actual metric
availability must also be checked through the UI.

## Load Testing

Run the application load test:

    bash scripts/load-test.sh 300 10

Observe application throughput, CPU utilization,
response latency and HPA behavior.

A lightweight application may require a different
load profile to trigger horizontal scaling.

## Storage and Retention

Prometheus configuration:

- Replicas: 1
- Retention: 24 hours
- Retention size: 1 GB
- Scrape interval: 30 seconds
- Evaluation interval: 30 seconds
- Temporary storage: emptyDir with 2 GiB size limit

Grafana persistence is disabled.

Monitoring history may be lost when pods are recreated.
The provisioned dashboard and alert configuration
remain recoverable from Git.

## Security

- No public monitoring LoadBalancer services.
- No monitoring Ingress resources.
- Private Kubernetes API endpoint.
- Administrator-controlled installation.
- Localhost-only port forwarding.
- Grafana anonymous authentication disabled.
- Credentials excluded from Git.

## Cleanup

Verify the target Kubernetes context first.

    bash scripts/uninstall-monitoring.sh --confirm

This removes the custom monitoring resources and
uninstalls the monitoring Helm release.

The monitoring namespace and shared monitoring CRDs
are intentionally retained.

The Java application and EKS infrastructure are not
removed by this script.

## Offline Validation Results

| Validation | Result |
|---|---|
| Helm lint | Passed |
| Helm template rendering | Passed |
| Rendered Kubernetes resources | 119 |
| Private ClusterIP services | 7 |
| Public monitoring services | 0 |
| Grafana dashboard panels | 12 |
| Custom alert rules | 10 |
| Dashboard PromQL expressions | 16 |
| Promtool rule validation | Passed |
| Bash syntax validation | Passed |
| Git whitespace validation | Passed |

## Current Limitations

The monitoring configuration has passed offline
validation but has not yet been deployed to AWS EKS.

Live scrape targets, metric availability, alert
evaluation, dashboard provisioning, resource scheduling
and autoscaling must be verified during Phase 14.

The current demonstration uses two t3.medium workers,
single-replica monitoring components and temporary storage.

Production environments require additional capacity
planning, persistent storage, high availability,
notification routing and access controls.

## Phase 14A.7 Pre-deployment Hardening

### Secure EKS Connectivity

All monitoring lifecycle scripts invoke
scripts/verify-eks-context.sh before live Kubernetes operations.

The guard checks cluster status, private-only connectivity,
certificate authority identity, endpoint identity,
TLS server hostname and API reachability.

Direct private connectivity and the SSM tunnel
on local port 16443 are supported.

### Helm Installation Reliability

The kube-prometheus-stack chart is pinned to 94.4.1.

The same downloaded chart archive is used for
Helm linting and installation.

### Monitoring Service Discovery

| Service | Port |
|---|---|
| monitoring-grafana | 80 |
| monitoring-kube-prometheus-prometheus | 9090 |
| monitoring-kube-prometheus-alertmanager | 9093 |

Verification checks exact service names, ClusterIP
service types and expected ports.

### Offline Validation

- 12 Grafana dashboard panels.
- 16 PromQL expressions.
- 10 custom alert rules.
- Dashboard ConfigMap consistency.
- ServiceMonitor selector and port validation.
- Helm lint and template validation.
- Prometheus rule syntax validation.
- Private monitoring service configuration.

### Cleanup Safety

Monitoring removal requires explicit --confirm approval.

The EKS context guard runs before resource deletion.

The namespace and shared CRDs are retained.

### Runtime Limitations

Prometheus uses ephemeral storage with 24-hour
retention and a 1GB retention size.

Worker-node scheduling capacity, EKS connectivity,
scrape health and alert evaluation require live testing.

External Alertmanager notification delivery is not configured.

Offline validation does not guarantee runtime compatibility.
