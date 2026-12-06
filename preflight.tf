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
  availability_zones  = slice(sort(data.aws_availability_zones.available.names), 0, min(2, length(data.aws_availability_zones.available.names)))
  candidates          = distinct(concat(var.jenkins_candidates, var.worker_candidates))
  eligible_candidates = [
    for name in local.candidates : name
    if (!var.require_free_tier_eligible || contains(data.aws_ec2_instance_types.eligible.instance_types, name)) &&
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
    2 * data.aws_ec2_instance_type.candidate[local.worker_type].default_vcpus, 0
  )
}

data "aws_servicequotas_service_quota" "ec2" {
  service_code = "ec2"
  quota_code   = "L-1216C47A"
}

data "aws_ebs_encryption_by_default" "current" {}

resource "terraform_data" "preflight" {
  input = data.aws_caller_identity.current.account_id

  lifecycle {
    precondition {
      condition     = length(local.availability_zones) == 2
      error_message = "Two availability zones are required."
    }
    precondition {
      condition     = local.jenkins_type != null && local.worker_type != null
      error_message = "No compatible eligible x86_64 instances found in both selected zones."
    }
    precondition {
      condition     = local.required_vcpus > 0 && data.aws_servicequotas_service_quota.ec2.value >= local.required_vcpus
      error_message = "The regional Standard On-Demand vCPU quota is insufficient."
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
