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

## Installation

The root deployment automatically installs monitoring from the private bootstrap host after EKS add-ons are ready. The installer validates cluster identity, creates the namespace and Grafana secret, validates the pinned Helm chart, installs monitoring and applies the custom resources. Jenkins does not need cluster administrator access.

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

## Accessing monitoring services

Grafana, Prometheus and Alertmanager remain private ClusterIP services. AWS console Session Manager provides a browser shell on the bootstrap host, not direct dashboard browser access. See [AWS console access](secure-browser-access.md). Never expose credentials or public monitoring ports.

## Runtime Verification

The root deployment automatically verifies monitoring after application deployment. From the bootstrap host, use the deployed script and its correct cluster environment for troubleshooting.

The verification script checks:

- Helm release status.
- Monitoring pods and services.
- Prometheus readiness.
- Grafana health.
- Alertmanager readiness.
- At least two healthy application scrape targets.
- All 10 custom alerting rules.

Grafana dashboard provisioning and actual metric availability require live evidence. Use authorized cloud-side API checks; direct private dashboard browser access is not part of the current workflow.

## Load Testing

The optional load-test script requires an authorized cloud-side checkout and the verified EKS context; it is not part of automatic bootstrap. Do not run load tests during destruction preparation.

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
- Private administration through the bootstrap host.
- Grafana anonymous authentication disabled.
- Credentials excluded from Git.

## Cleanup

Use the [safe destruction procedure](safe-destruction.md). The monitoring uninstaller requires explicit confirmation and verifies the cluster before removing custom resources and the Helm release. It retains the namespace and shared CRDs; the full preparation workflow then removes the dedicated namespace.

## Earlier offline validation results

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

The monitoring configuration has passed offline validation but has not yet been deployed to AWS EKS in the automated root stack. The table records earlier checks; see [validation](validation.md) for the current CI scope.

Live scrape targets, metric availability, alert
evaluation, dashboard provisioning, resource scheduling
and autoscaling require live verification.

The root deployment selects two eligible worker instances,
single-replica monitoring components and temporary storage.

Production environments require additional capacity
planning, persistent storage, high availability,
notification routing and access controls.

## Bootstrap reliability

The installation permits two bounded Helm upgrade/install attempts against the same pinned chart. Verification retries failed local-only port forwards and transient application-target HTTP requests. Installation and verification failures emit workload status and recent namespace events, not Kubernetes Secrets. Monitoring has a dedicated failure marker separate from EKS readiness. Jenkins initial build still depends on successful monitoring readiness. Inspect the bootstrap log through authorized Session Manager access if a failure persists; no automatic destructive uninstall or security bypass is used. Offline validation does not establish live health.
