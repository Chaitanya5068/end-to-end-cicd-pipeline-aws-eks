# EKS supplies the optimized AMI and bootstrap configuration.
# Do not specify an AMI, subnet, instance profile or security groups here.
resource "aws_launch_template" "workers" {
  name_prefix = "${var.node_group_name}-"

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = var.node_disk_size
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name        = "ec2-eks-worker"
      Project     = "end-to-end-cicd-pipeline-aws-eks"
      Environment = "dev"
      ManagedBy   = "Terraform"
      Component   = "EKSWorker"
      Deployment  = var.name_prefix
    }
  }

  tag_specifications {
    resource_type = "volume"

    tags = {
      Name        = "ebs-eks-worker"
      Project     = "end-to-end-cicd-pipeline-aws-eks"
      Environment = "dev"
      ManagedBy   = "Terraform"
      Component   = "EKSWorker"
      Deployment  = var.name_prefix
    }
  }

  tags = {
    Name = "lt-eks-workers"
  }
}
