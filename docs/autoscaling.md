# Cluster Autoscaler

Root defaults enable autoscaling with minimum 2, initial desired 2 and maximum 4 workers. No new required terminal inputs. The optional enable_cluster_autoscaler=false override retains the previous fixed two-node configuration. Terraform ignores subsequent changes to desired capacity so the controller owns it. Review planned changes before changing an existing deployment; bootstrap asset changes can replace EC2.

The quota preflight reserves maximum capacity, not just initial capacity: Jenkins plus bootstrap plus up to four workers. With two-vCPU instances, this is 12 vCPUs, excluding other regional instances and update reserve. The earlier 8-vCPU account quota is insufficient; request 16 for headroom. Preparation skips the capacity check. A quota check is not a capacity reservation.

EKS managed node groups automatically tag their backing ASGs for discovery. The autoscaler role restricts scaling mutations to ASGs bearing both deployment tags and trusts only the dedicated kube-system service account via IRSA. No static credentials. Helm chart 9.61.0 explicitly overrides its image to the reviewed v1.36.2 release matching EKS 1.36; other cluster minors require a reviewed upgrade. Bootstrap waits for the monitoring CRDs, installs the controller, checks rollout and discovery, then marks monitoring ready. Prometheus scrapes the internal service using the chart ServiceMonitor. Grafana can use cluster_autoscaler_nodes_count and kube_node_info; inspect the actual series in Prometheus before building queries.

HPA scales pods; Cluster Autoscaler adds nodes for unschedulable pods with valid resource requests, not CPU utilization directly. Scale-down may be delayed or prevented by system pods, local storage, disruption budgets and utilization. Do not weaken eviction protections simply to force a demo.

During authorized live testing use the bounded load-test script from the private bootstrap instance, verify HPA independently and record node scale-up/down, then remove test workload. Observe controller status, logs, node readiness, and Prometheus metrics. The script does not require AWS CLI. Safe destruction stops the autoscaler before removing the application and retains the ALB controller until load balancers disappear. The autoscaler Helm resources disappear with the cluster; no shared namespace is deleted.

CI checks the configuration and renders the pinned chart; actual IRSA, discovery, scaling and scale-down require live AWS validation.
