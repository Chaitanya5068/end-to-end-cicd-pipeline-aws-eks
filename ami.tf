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
