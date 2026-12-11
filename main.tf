data "aws_caller_identity" "current" {}

resource "random_id" "deployment" {
  byte_length = 6
}

locals {
  name_prefix = "devops-${random_id.deployment.hex}"
}

# Explicit opt-in while service orchestration is unfinished.
resource "terraform_data" "foundation_guard" {
  lifecycle {
    precondition {
      condition     = var.enable_infrastructure
      error_message = "Platform integration is unfinished. Explicitly opt in only for authorized integration tests."
    }
  }
}

module "logging" {
  source = "./terraform/modules/logging"

  bucket_name    = "${local.name_prefix}-${data.aws_caller_identity.current.account_id}-logs"
  retention_days = var.log_retention_days
  force_destroy  = var.delete_log_archive

  depends_on = [terraform_data.foundation_guard, terraform_data.preflight]
}

# ---------------------------------------
# VPC Networking Module
# ---------------------------------------

module "vpc" {
  depends_on = [terraform_data.preflight, terraform_data.foundation_guard]

  source = "./terraform/modules/vpc"

  vpc_name             = "vpc-devops"
  vpc_cidr             = "10.0.0.0/16"
  availability_zones   = local.availability_zones
  public_subnet_cidrs  = ["10.0.1.0/24", "10.0.2.0/24"]
  private_subnet_cidrs = ["10.0.11.0/24", "10.0.12.0/24"]
  enable_nat_gateway   = true
}

# ---------------------------------------
# IAM Module
# ---------------------------------------

module "iam" {
  depends_on = [terraform_data.preflight, terraform_data.foundation_guard]

  source = "./terraform/modules/iam"

  aws_region          = var.aws_region
  name_prefix         = local.name_prefix
  eks_cluster_name    = "${local.name_prefix}-eks"
  ecr_repository_name = "${local.name_prefix}-java-app"
}

# ---------------------------------------
# Jenkins Module
# ---------------------------------------

module "jenkins" {
  source = "./terraform/modules/jenkins"

  name_prefix    = local.name_prefix
  ami_id         = terraform_data.platform_ami.output
  use_pinned_ami = true

  aws_region            = var.aws_region
  eks_cluster_name      = "${local.name_prefix}-eks"
  ecr_repository_name   = "${local.name_prefix}-java-app"
  application_namespace = "devops"
  repository_branch     = var.repository_branch

  vpc_id    = module.vpc.vpc_id
  subnet_id = module.vpc.public_subnet_ids[0]

  instance_type    = coalesce(local.jenkins_type, "m7i-flex.large")
  root_volume_size = 50

  iam_instance_profile_name = module.iam.jenkins_instance_profile_name

  logs_bucket_name         = module.logging.bucket_name
  ec2_log_group            = aws_cloudwatch_log_group.runtime["ec2"].name
  notification_topic_arn   = var.enable_notifications ? module.notifications[0].topic_arn : ""
  enable_disaster_recovery = var.enable_disaster_recovery

  scripts_directory = "${path.module}/scripts"

  depends_on = [
    module.vpc,
    module.iam,
    aws_iam_role_policy.jenkins_archive
  ]
}

# ---------------------------------------
# ECR Module
# ---------------------------------------

module "ecr" {
  depends_on = [terraform_data.preflight, terraform_data.foundation_guard]

  source = "./terraform/modules/ecr"

  repository_name = "${local.name_prefix}-java-app"

  image_retention_count         = 10
  untagged_image_retention_days = 7

  force_delete = true
}

# ---------------------------------------
# EKS Module
# ---------------------------------------

module "eks" {
  source = "./terraform/modules/eks"

  aws_region  = var.aws_region
  name_prefix = local.name_prefix

  cluster_name          = "${local.name_prefix}-eks"
  cluster_version       = var.eks_cluster_version
  pinned_addon_versions = var.prepare_destroy ? var.destroy_addon_versions : {}

  vpc_id             = module.vpc.vpc_id
  private_subnet_ids = module.vpc.private_subnet_ids

  cluster_role_arn = module.iam.eks_cluster_role_arn
  node_role_arn    = module.iam.eks_node_role_arn

  jenkins_role_arn          = module.iam.jenkins_role_arn
  jenkins_security_group_id = module.jenkins.security_group_id

  admin_principal_arn = data.aws_caller_identity.current.arn

  node_group_name     = "${local.name_prefix}-workers"
  node_instance_types = [coalesce(local.worker_type, "c7i-flex.large")]

  node_min_size     = local.node_min_size
  node_desired_size = local.node_desired_size
  node_max_size     = local.node_max_size

  node_disk_size        = 30
  log_retention_days    = 7
  application_namespace = "devops"

  depends_on = [
    module.vpc,
    module.iam
  ]
}

# ---------------------------------------
# EKS Add-ons IAM Module
# ---------------------------------------

module "eks_addons" {
  source = "./terraform/modules/eks-addons"

  name_prefix = local.name_prefix

  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_issuer_url   = module.eks.oidc_issuer_url

  controller_namespace       = "kube-system"
  controller_service_account = "aws-load-balancer-controller"
}
