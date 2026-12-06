# ---------------------------------------
# VPC Networking Module
# ---------------------------------------

module "vpc" {
  source = "../../modules/vpc"

  vpc_name             = var.vpc_name
  vpc_cidr             = var.vpc_cidr
  availability_zones   = var.availability_zones
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
  enable_nat_gateway   = var.enable_nat_gateway
}

# ---------------------------------------
# IAM Module
# ---------------------------------------

module "iam" {
  source = "../../modules/iam"

  aws_region          = var.aws_region
  name_prefix         = var.name_prefix
  eks_cluster_name    = var.eks_cluster_name
  ecr_repository_name = var.ecr_repository_name
}

# ---------------------------------------
# Jenkins Module
# ---------------------------------------

module "jenkins" {
  source = "../../modules/jenkins"

  name_prefix = var.name_prefix

  aws_region            = var.aws_region
  eks_cluster_name      = var.eks_cluster_name
  ecr_repository_name   = var.ecr_repository_name
  application_namespace = var.application_namespace

  vpc_id    = module.vpc.vpc_id
  subnet_id = module.vpc.public_subnet_ids[0]

  instance_type    = var.jenkins_instance_type
  root_volume_size = var.jenkins_root_volume_size

  iam_instance_profile_name = module.iam.jenkins_instance_profile_name

  scripts_directory = "${path.module}/../../../scripts"

  depends_on = [
    module.vpc,
    module.iam
  ]
}

# ---------------------------------------
# ECR Module
# ---------------------------------------

module "ecr" {
  source = "../../modules/ecr"

  repository_name = var.ecr_repository_name

  image_retention_count         = var.ecr_image_retention_count
  untagged_image_retention_days = var.ecr_untagged_retention_days

  force_delete = var.ecr_force_delete
}

# ---------------------------------------
# EKS Module
# ---------------------------------------

module "eks" {
  source = "../../modules/eks"

  aws_region  = var.aws_region
  name_prefix = var.name_prefix

  cluster_name    = var.eks_cluster_name
  cluster_version = var.eks_cluster_version

  vpc_id             = module.vpc.vpc_id
  private_subnet_ids = module.vpc.private_subnet_ids

  cluster_role_arn = module.iam.eks_cluster_role_arn
  node_role_arn    = module.iam.eks_node_role_arn

  jenkins_role_arn          = module.iam.jenkins_role_arn
  jenkins_security_group_id = module.jenkins.security_group_id

  admin_principal_arn = var.eks_admin_principal_arn

  node_group_name     = var.eks_node_group_name
  node_instance_types = var.eks_node_instance_types

  node_min_size     = var.eks_node_min_size
  node_desired_size = var.eks_node_desired_size
  node_max_size     = var.eks_node_max_size

  node_disk_size        = var.eks_node_disk_size
  log_retention_days    = var.eks_log_retention_days
  application_namespace = var.application_namespace

  depends_on = [
    module.vpc,
    module.iam
  ]
}

# ---------------------------------------
# EKS Add-ons IAM Module
# ---------------------------------------

module "eks_addons" {
  source = "../../modules/eks-addons"

  name_prefix = var.name_prefix

  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_issuer_url   = module.eks.oidc_issuer_url

  controller_namespace       = "kube-system"
  controller_service_account = "aws-load-balancer-controller"
}
