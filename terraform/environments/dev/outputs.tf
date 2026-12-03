output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}

output "vpc_cidr" {
  description = "VPC CIDR block"
  value       = module.vpc.vpc_cidr
}

output "public_subnet_ids" {
  description = "Public subnet IDs"
  value       = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  description = "Private subnet IDs"
  value       = module.vpc.private_subnet_ids
}

output "internet_gateway_id" {
  description = "Internet Gateway ID"
  value       = module.vpc.internet_gateway_id
}

output "nat_gateway_id" {
  description = "NAT Gateway ID"
  value       = module.vpc.nat_gateway_id
}

output "nat_public_ip" {
  description = "NAT Gateway public IP"
  value       = module.vpc.nat_public_ip
}

output "public_route_table_id" {
  description = "Public route table ID"
  value       = module.vpc.public_route_table_id
}

output "private_route_table_id" {
  description = "Private route table ID"
  value       = module.vpc.private_route_table_id
}

# ---------------------------------------
# IAM Outputs
# ---------------------------------------

output "jenkins_role_arn" {
  description = "Jenkins IAM role ARN"
  value       = module.iam.jenkins_role_arn
}

output "jenkins_instance_profile_name" {
  description = "Jenkins instance profile name"
  value       = module.iam.jenkins_instance_profile_name
}

output "jenkins_policy_arn" {
  description = "Jenkins custom IAM policy ARN"
  value       = module.iam.jenkins_policy_arn
}

output "eks_cluster_role_arn" {
  description = "EKS cluster IAM role ARN"
  value       = module.iam.eks_cluster_role_arn
}

output "eks_node_role_arn" {
  description = "EKS worker node IAM role ARN"
  value       = module.iam.eks_node_role_arn
}