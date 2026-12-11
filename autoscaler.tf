# Fixed defaults: no new mandatory interactive input.
variable "enable_cluster_autoscaler" {
  description = "Enable Cluster Autoscaler; defaults to true"
  type        = bool
  default     = true
  nullable    = false
}

locals {
  node_min_size     = 2
  node_desired_size = 2
  node_max_size     = tonumber(terraform_data.worker_capacity.output)
}

# Pin the quota-derived ceiling for the deployment lifetime. A fresh deployment
# recalculates it; preparation must not resize a live node group.
resource "terraform_data" "worker_capacity" {
  input = local.capacity_ceiling

  lifecycle {
    ignore_changes = [input]

    precondition {
      condition     = var.prepare_destroy || local.affordable_workers >= local.node_min_size
      error_message = "Insufficient regional vCPU quota for the minimum two workers and platform instances."
    }
  }
}

module "cluster_autoscaler" {
  count  = var.enable_cluster_autoscaler ? 1 : 0
  source = "./terraform/modules/cluster-autoscaler"

  name_prefix       = local.name_prefix
  cluster_name      = module.eks.cluster_name
  node_group_arn    = module.eks.node_group_arn
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_issuer_url   = module.eks.oidc_issuer_url
}

output "worker_node_limits" {
  value = {
    min     = local.node_min_size
    initial = local.node_desired_size
    max     = local.node_max_size
  }
}
