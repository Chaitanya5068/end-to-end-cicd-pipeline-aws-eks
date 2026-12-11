# BEGIN SOURCE: main.tf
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
# END SOURCE: main.tf

# BEGIN SOURCE: ami.tf
# Resolve the image outside dependent modules and retain the initial selection.
# Changing the revision explicitly selects a new image and requires plan review.
data "aws_ami" "platform" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

resource "terraform_data" "platform_ami" {
  input            = data.aws_ami.platform.id
  triggers_replace = var.platform_ami_revision

  lifecycle {
    ignore_changes = [input]
  }
}

output "platform_ami_id" {
  description = "Ubuntu AMI selected for this deployment"
  value       = terraform_data.platform_ami.output
}
# END SOURCE: ami.tf

# BEGIN SOURCE: preflight.tf
data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "zone-type"
    values = ["availability-zone"]
  }
}

data "aws_ec2_instance_types" "eligible" {
  filter {
    name   = "free-tier-eligible"
    values = ["true"]
  }
}

data "aws_ec2_instance_type_offerings" "zones" {
  for_each      = toset(local.availability_zones)
  location_type = "availability-zone"

  filter {
    name   = "location"
    values = [each.key]
  }
}

locals {
  availability_zones = slice(sort(data.aws_availability_zones.available.names), 0, min(2, length(data.aws_availability_zones.available.names)))
  candidates         = distinct(concat(var.jenkins_candidates, var.worker_candidates))
  eligible_candidates = [
    for name in local.candidates : name
    if(!var.require_free_tier_eligible || contains(data.aws_ec2_instance_types.eligible.instance_types, name)) &&
    alltrue([for zone in data.aws_ec2_instance_type_offerings.zones : contains(zone.instance_types, name)])
  ]
}

data "aws_ec2_instance_type" "candidate" {
  for_each      = toset(local.eligible_candidates)
  instance_type = each.key
}

locals {
  jenkins_compatible = [
    for name in var.jenkins_candidates : name
    if try(alltrue([
      data.aws_ec2_instance_type.candidate[name].memory_size >= 8192,
      data.aws_ec2_instance_type.candidate[name].default_vcpus >= 2,
      contains(data.aws_ec2_instance_type.candidate[name].supported_architectures, "x86_64")
    ]), false)
  ]
  worker_compatible = [
    for name in var.worker_candidates : name
    if try(alltrue([
      data.aws_ec2_instance_type.candidate[name].memory_size >= 4096,
      data.aws_ec2_instance_type.candidate[name].default_vcpus >= 2,
      contains(data.aws_ec2_instance_type.candidate[name].supported_architectures, "x86_64")
    ]), false)
  ]
  jenkins_type = try(local.jenkins_compatible[0], null)
  worker_type  = try(local.worker_compatible[0], null)

  jenkins_vcpus = try(data.aws_ec2_instance_type.candidate[local.jenkins_type].default_vcpus, 0)
  worker_vcpus  = try(data.aws_ec2_instance_type.candidate[local.worker_type].default_vcpus, 0)
}

data "aws_servicequotas_service_quota" "ec2" {
  service_code = "ec2"
  quota_code   = "L-1216C47A"
}

data "aws_ebs_encryption_by_default" "current" {}

# Count all active regional EC2 instances conservatively, including other quota families.
# Preparation must remain possible when the deployment itself consumes the quota.
data "aws_instances" "active" {
  count = var.prepare_destroy ? 0 : 1

  instance_state_names = ["pending", "running", "stopping", "shutting-down"]
}

data "aws_instance" "active" {
  for_each    = var.prepare_destroy ? toset([]) : toset(data.aws_instances.active[0].ids)
  instance_id = each.key
}

data "aws_ec2_instance_type" "active" {
  for_each      = toset([for instance in data.aws_instance.active : instance.instance_type])
  instance_type = each.key
}

locals {
  active_vcpus = sum(concat([0], [for instance in data.aws_instance.active : data.aws_ec2_instance_type.active[instance.instance_type].default_vcpus]))

  # Read existing capacity without depending on modules guarded by preflight.
  # Credit only running/pending instances with matching deployment identity and type.
  # Cap each role separately so surplus instances cannot mask missing capacity.
  existing_jenkins = length([
    for instance in data.aws_instance.active : instance.id
    if contains(["running", "pending"], instance.instance_state) &&
    instance.instance_type == local.jenkins_type &&
    instance.iam_instance_profile == "${local.name_prefix}-jenkins-instance-profile"
  ])
  existing_bootstrap = length([
    for instance in data.aws_instance.active : instance.id
    if contains(["running", "pending"], instance.instance_state) &&
    instance.instance_type == local.worker_type &&
    instance.iam_instance_profile == "${local.name_prefix}-bootstrap"
  ])
  existing_workers = length([
    for instance in data.aws_instance.active : instance.id
    if contains(["running", "pending"], instance.instance_state) &&
    instance.instance_type == local.worker_type &&
    lookup(instance.tags, "eks:cluster-name", "") == "${local.name_prefix}-eks" &&
    lookup(instance.tags, "eks:nodegroup-name", "") == "${local.name_prefix}-workers"
  ])
  # Remove only capacity already belonging to this deployment from the
  # regional usage count, then reserve platform instances and update headroom.
  # Surplus workers beyond the supported ceiling remain counted as other usage.
  credited_vcpus = min(1, local.existing_jenkins) * local.jenkins_vcpus + (min(1, local.existing_bootstrap) + min(4, local.existing_workers)) * local.worker_vcpus
  other_vcpus    = max(0, local.active_vcpus - local.credited_vcpus)

  affordable_workers = local.worker_vcpus > 0 ? max(0, floor(
    (data.aws_servicequotas_service_quota.ec2.value - local.other_vcpus - local.jenkins_vcpus - local.worker_vcpus - var.additional_update_vcpus) / local.worker_vcpus
  )) : 0
  capacity_ceiling = var.enable_cluster_autoscaler ? max(local.node_min_size, min(4, local.affordable_workers)) : local.node_min_size

  required_vcpus = local.jenkins_vcpus + (1 + local.node_max_size) * local.worker_vcpus

  # Recheck the pinned maximum, not just the initial size. Count surplus
  # instances independently if an existing group exceeds its stored ceiling.
  incremental_vcpus = (1 - min(1, local.existing_jenkins)) * local.jenkins_vcpus + (1 + local.node_max_size - min(1, local.existing_bootstrap) - min(local.node_max_size, local.existing_workers)) * local.worker_vcpus
  projected_vcpus   = local.active_vcpus + local.incremental_vcpus + var.additional_update_vcpus
}

resource "terraform_data" "preflight" {
  input = data.aws_caller_identity.current.account_id

  lifecycle {
    ignore_changes = [input]

    precondition {
      condition     = length(local.availability_zones) == 2
      error_message = "Two availability zones are required."
    }
    precondition {
      condition     = local.jenkins_type != null && local.worker_type != null
      error_message = "No compatible eligible x86_64 instances found in both selected zones."
    }
    precondition {
      condition     = var.prepare_destroy || (local.jenkins_vcpus > 0 && local.worker_vcpus > 0 && data.aws_servicequotas_service_quota.ec2.value >= local.projected_vcpus)
      error_message = "Insufficient conservative regional vCPU headroom for the deployment's pinned maximum worker capacity and requested update reserve. Review existing instances, replacement plans and quota; do not bypass the check."
    }
    precondition {
      condition     = var.prepare_destroy || !var.enable_cluster_autoscaler || var.eks_cluster_version == "1.36"
      error_message = "The reviewed Cluster Autoscaler image supports EKS 1.36 only."
    }
    precondition {
      condition     = data.aws_ebs_encryption_by_default.current.enabled
      error_message = "Enable regional EBS encryption by default before deployment."
    }
    precondition {
      condition     = can(regex(":iam::[0-9]{12}:user/", data.aws_caller_identity.current.arn))
      error_message = "Use a dedicated IAM user, not root or an assumed role."
    }
  }
}
# END SOURCE: preflight.tf
