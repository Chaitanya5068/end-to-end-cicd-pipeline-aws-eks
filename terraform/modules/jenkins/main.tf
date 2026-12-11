locals {
  bootstrap_scripts = [
    "setup.sh",
    "java.sh",
    "maven.sh",
    "git.sh",
    "docker.sh",
    "jenkins.sh",
    "kubectl.sh",
    "helm.sh",
    "kustomize.sh",
    "sonarqube.sh",
    "trivy.sh",
    "verify.sh",
    "install-ec2-logging.sh",
    "configure-jenkins.sh",
    "initial-build.py"
  ]

  installation_scripts = {
    for filename in local.bootstrap_scripts :
    filename => base64encode(
      replace(
        file("${var.scripts_directory}/${filename}"),
        "\r\n",
        "\n"
      )
    )
  }

  user_data = replace(
    templatefile("${path.module}/user-data.sh.tftpl", {
      scripts = local.installation_scripts
      deployment_config = base64encode(jsonencode({
        aws_region               = var.aws_region
        eks_cluster_name         = var.eks_cluster_name
        ecr_repository_name      = var.ecr_repository_name
        application_namespace    = var.application_namespace
        logs_bucket_name         = var.logs_bucket_name
        ec2_log_group            = var.ec2_log_group
        repository_branch        = var.repository_branch
        notification_topic_arn   = var.notification_topic_arn
        enable_disaster_recovery = var.enable_disaster_recovery
      }))
    }),
    "\r\n",
    "\n"
  )

  user_data_base64 = base64gzip(local.user_data)

  user_data_size = (
    length(local.user_data_base64) * 3 / 4
    -length(regexall("=", local.user_data_base64))
  )
}

resource "aws_instance" "jenkins" {
  ami           = var.use_pinned_ami ? var.ami_id : data.aws_ami.ubuntu[0].id
  instance_type = var.instance_type

  subnet_id                   = var.subnet_id
  associate_public_ip_address = true

  vpc_security_group_ids = [
    aws_security_group.jenkins.id
  ]

  iam_instance_profile = var.iam_instance_profile_name

  depends_on = [
    aws_vpc_security_group_egress_rule.jenkins_outbound
  ]

  user_data_base64            = local.user_data_base64
  user_data_replace_on_change = true

  monitoring = false

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_size
    encrypted             = true
    delete_on_termination = true

    tags = {
      Name = "ebs-jenkins"
    }
  }

  dynamic "credit_specification" {
    for_each = can(regex("^t[0-9]", var.instance_type)) ? [1] : []

    content {
      cpu_credits = "standard"
    }
  }

  lifecycle {
    precondition {
      condition     = local.user_data_size <= 16384
      error_message = "EC2 user data exceeds the 16 KiB limit."
    }

    precondition {
      condition = alltrue([
        for content in values(local.installation_scripts) :
        length(trimspace(base64decode(content))) > 0
      ])

      error_message = "One or more bootstrap installation scripts are empty."
    }
  }

  tags = {
    Name = "ec2-jenkins"
    Role = "CI-CD"
  }
}
