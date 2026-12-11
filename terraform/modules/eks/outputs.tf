output "cluster_name" {
  description = "EKS cluster name"
  value       = aws_eks_cluster.main.name
}

output "cluster_arn" {
  description = "EKS cluster ARN"
  value       = aws_eks_cluster.main.arn
}

output "cluster_endpoint" {
  description = "Private Kubernetes API endpoint"
  value       = aws_eks_cluster.main.endpoint
}

output "cluster_version" {
  description = "Kubernetes version"
  value       = aws_eks_cluster.main.version
}

output "cluster_certificate_authority_data" {
  description = "Cluster certificate authority data"
  value       = aws_eks_cluster.main.certificate_authority[0].data
}

output "cluster_security_group_id" {
  description = "EKS managed cluster security group"
  value       = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

output "additional_security_group_id" {
  description = "Additional EKS security group"
  value       = aws_security_group.cluster.id
}

output "node_group_name" {
  description = "Managed worker node group name"
  value       = aws_eks_node_group.main.node_group_name
}

output "node_group_arn" {
  description = "Managed worker node group ARN"
  value       = aws_eks_node_group.main.arn
}

output "oidc_provider_arn" {
  description = "EKS OIDC provider ARN"
  value       = aws_iam_openid_connect_provider.eks.arn
}

output "oidc_issuer_url" {
  description = "EKS OIDC issuer URL"
  value       = aws_eks_cluster.main.identity[0].oidc[0].issuer
}

output "vpc_cni_role_arn" {
  description = "VPC CNI IAM role ARN"
  value       = aws_iam_role.vpc_cni.arn
}

output "addon_versions" {
  description = "Installed EKS managed add-on versions"

  value = {
    vpc_cni    = aws_eks_addon.vpc_cni.addon_version
    coredns    = aws_eks_addon.coredns.addon_version
    kube_proxy = aws_eks_addon.kube_proxy.addon_version
  }
}

output "worker_asg_name" {
  description = "Managed node group's backing Auto Scaling group for aggregate EC2 metrics"
  value       = aws_eks_node_group.main.resources[0].autoscaling_groups[0].name
}
