output "deployment_id" {
  value = random_id.deployment.hex
}

output "logs_bucket_name" {
  value = module.logging.bucket_name
}

output "logs_console_url" {
  value = "https://s3.console.aws.amazon.com/s3/buckets/${module.logging.bucket_name}?region=${var.aws_region}"
}

output "deployment_status" {
  value      = var.prepare_destroy ? "DESTROY_PREPARATION_REQUESTED" : "APPLICATION_READINESS_VERIFIED"
  depends_on = [aws_ssm_association.application_ready]
}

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

# ---------------------------------------
# Jenkins Outputs
# ---------------------------------------

output "jenkins_instance_id" {
  description = "Jenkins EC2 instance ID"
  value       = module.jenkins.instance_id
}

output "jenkins_public_ip" {
  description = "Jenkins public IP address"
  value       = module.jenkins.public_ip
}

output "jenkins_private_ip" {
  description = "Jenkins private IP address"
  value       = module.jenkins.private_ip
}

output "jenkins_security_group_id" {
  description = "Jenkins security group ID"
  value       = module.jenkins.security_group_id
}

output "jenkins_ami_id" {
  description = "Selected Ubuntu AMI"
  value       = module.jenkins.ami_id
}

output "jenkins_user_data_size" {
  description = "Rendered user-data size in bytes"
  value       = module.jenkins.user_data_size_bytes
}

output "jenkins_instance_type" {
  description = "Jenkins instance type"
  value       = module.jenkins.instance_type
}

# ---------------------------------------
# ECR Outputs
# ---------------------------------------

output "ecr_repository_name" {
  description = "ECR repository name"
  value       = module.ecr.repository_name
}

output "ecr_repository_url" {
  description = "ECR repository URL"
  value       = module.ecr.repository_url
}

output "ecr_repository_arn" {
  description = "ECR repository ARN"
  value       = module.ecr.repository_arn
}

output "ecr_registry_id" {
  description = "ECR registry ID"
  value       = module.ecr.registry_id
}

# ---------------------------------------
# EKS Outputs
# ---------------------------------------

output "eks_cluster_name" {
  value = module.eks.cluster_name
}

output "eks_cluster_arn" {
  value = module.eks.cluster_arn
}

output "eks_cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "eks_cluster_version" {
  value = module.eks.cluster_version
}

output "eks_cluster_security_group_id" {
  value = module.eks.cluster_security_group_id
}

output "eks_node_group_name" {
  value = module.eks.node_group_name
}

output "eks_node_group_arn" {
  value = module.eks.node_group_arn
}

output "eks_oidc_provider_arn" {
  value = module.eks.oidc_provider_arn
}

output "eks_oidc_issuer_url" {
  value = module.eks.oidc_issuer_url
}

output "eks_vpc_cni_role_arn" {
  value = module.eks.vpc_cni_role_arn
}

output "eks_addon_versions" {
  value = module.eks.addon_versions
}

# ---------------------------------------
# EKS Add-ons Outputs
# ---------------------------------------

output "alb_controller_role_arn" {
  description = "AWS Load Balancer Controller IAM role ARN"
  value       = module.eks_addons.alb_controller_role_arn
}

output "alb_controller_role_name" {
  description = "AWS Load Balancer Controller IAM role name"
  value       = module.eks_addons.alb_controller_role_name
}

output "alb_controller_policy_arn" {
  description = "AWS Load Balancer Controller IAM policy ARN"
  value       = module.eks_addons.alb_controller_policy_arn
}

output "alb_controller_namespace" {
  description = "AWS Load Balancer Controller namespace"
  value       = module.eks_addons.controller_namespace
}

output "alb_controller_service_account" {
  description = "AWS Load Balancer Controller service account"
  value       = module.eks_addons.controller_service_account
}

output "selected_worker_instance_type" {
  value = local.worker_type
}

output "required_vcpus" {
  value = local.required_vcpus
}

output "regional_vcpu_quota" {
  value = data.aws_servicequotas_service_quota.ec2.value
}

output "aws_console_urls" {
  description = "AWS console entry points; administrative services remain private"
  value = {
    ec2             = "https://${var.aws_region}.console.aws.amazon.com/ec2/home?region=${var.aws_region}#Instances:"
    eks             = "https://${var.aws_region}.console.aws.amazon.com/eks/home?region=${var.aws_region}#/clusters/${module.eks.cluster_name}"
    ecr             = "https://${var.aws_region}.console.aws.amazon.com/ecr/repositories?region=${var.aws_region}"
    s3              = "https://s3.console.aws.amazon.com/s3/buckets/${module.logging.bucket_name}?region=${var.aws_region}"
    cloudwatch      = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}"
    session_manager = "https://${var.aws_region}.console.aws.amazon.com/systems-manager/session-manager/sessions?region=${var.aws_region}"
  }
}

output "expected_account_id" {
  description = "Authenticated deployment account (automatically discovered; retained for state compatibility)"
  value       = data.aws_caller_identity.current.account_id

  precondition {
    condition     = terraform_data.preflight.output == data.aws_caller_identity.current.account_id
    error_message = "Authenticated AWS account differs from the original deployment account. Use the original account and state."
  }
}

output "repository_branch" {
  value = var.repository_branch
}

output "active_regional_vcpus" {
  description = "Conservative count of active EC2 vCPUs before deployment; omitted during destruction preparation"
  value       = var.prepare_destroy ? null : local.active_vcpus
}
