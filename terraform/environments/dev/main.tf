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