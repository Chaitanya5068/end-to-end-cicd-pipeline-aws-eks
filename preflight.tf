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

  required_vcpus = try(
    data.aws_ec2_instance_type.candidate[local.jenkins_type].default_vcpus +
    3 * data.aws_ec2_instance_type.candidate[local.worker_type].default_vcpus, 0
  )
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
      condition     = var.prepare_destroy || (local.required_vcpus > 0 && data.aws_servicequotas_service_quota.ec2.value >= local.required_vcpus + local.active_vcpus)
      error_message = "Insufficient conservative regional vCPU headroom for a fresh deployment. Review existing instances and quota; do not bypass the check."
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
