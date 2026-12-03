locals {
  installation_scripts = {
    for filename in fileset(var.scripts_directory, "*.sh") :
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
    }),
    "\r\n",
    "\n"
  )

  user_data_base64 = base64encode(local.user_data)

  user_data_size = (
    length(local.user_data_base64) * 3 / 4
    -length(regexall("=", local.user_data_base64))
  )
}

resource "aws_instance" "jenkins" {
  ami           = data.aws_ami.ubuntu.id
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

  user_data                   = local.user_data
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
      Name = "${var.name_prefix}-jenkins-root-volume"
    }
  }

  credit_specification {
    cpu_credits = "standard"
  }

  lifecycle {
    precondition {
      condition     = local.user_data_size <= 16384
      error_message = "EC2 user data exceeds the 16 KiB limit."
    }

    precondition {
      condition     = contains(keys(local.installation_scripts), "setup.sh")
      error_message = "The setup.sh installation script is missing."
    }
  }

  tags = {
    Name = "${var.name_prefix}-jenkins-server"
    Role = "CI-CD"
  }
}