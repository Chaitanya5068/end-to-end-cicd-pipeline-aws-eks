resource "aws_iam_role" "bootstrap" {
  name = "${local.name_prefix}-bootstrap"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  tags = {
    Name = "iam-role-bootstrap"
  }
}

resource "aws_iam_role_policy_attachment" "bootstrap_ssm" {
  role       = aws_iam_role.bootstrap.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "bootstrap" {
  role = aws_iam_role.bootstrap.name
  name = "describe-cluster"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["eks:DescribeCluster"]
      Resource = module.eks.cluster_arn
      }, {
      Effect   = "Allow"
      Action   = ["s3:GetObject"]
      Resource = "${module.logging.bucket_arn}/bootstrap/*"
      }, {
      Effect   = "Allow"
      Action   = ["ssm:PutParameter"]
      Resource = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/${local.name_prefix}/application-url"
    }]
  })
}

resource "aws_iam_instance_profile" "bootstrap" {
  name = "${local.name_prefix}-bootstrap"
  role = aws_iam_role.bootstrap.name

  tags = {
    Name = "iam-profile-bootstrap"
  }
}

resource "aws_eks_access_entry" "bootstrap" {
  cluster_name  = module.eks.cluster_name
  principal_arn = aws_iam_role.bootstrap.arn
  type          = "STANDARD"

  tags = {
    Name = "eks-access-bootstrap"
  }
}

resource "aws_eks_access_policy_association" "bootstrap" {
  cluster_name  = module.eks.cluster_name
  principal_arn = aws_eks_access_entry.bootstrap.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

resource "aws_security_group" "bootstrap" {
  name   = "${local.name_prefix}-bootstrap"
  vpc_id = module.vpc.vpc_id

  tags = {
    Name = "sg-bootstrap"
  }
}

resource "aws_vpc_security_group_egress_rule" "bootstrap" {
  security_group_id = aws_security_group.bootstrap.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"

  tags = {
    Name = "rule-bootstrap-outbound"
  }
}

resource "aws_vpc_security_group_ingress_rule" "bootstrap_api" {
  security_group_id            = module.eks.additional_security_group_id
  referenced_security_group_id = aws_security_group.bootstrap.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443

  tags = {
    Name = "rule-bootstrap-eks-api"
  }
}

resource "aws_instance" "bootstrap" {
  ami                         = terraform_data.platform_ami.output
  instance_type               = coalesce(local.worker_type, "c7i-flex.large")
  subnet_id                   = module.vpc.private_subnet_ids[0]
  associate_public_ip_address = false
  vpc_security_group_ids      = [aws_security_group.bootstrap.id]
  iam_instance_profile        = aws_iam_instance_profile.bootstrap.name
  user_data_replace_on_change = true
  user_data_base64            = local.bootstrap_user_data

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  lifecycle {
    precondition {
      condition     = local.bootstrap_user_data_size <= 16384
      error_message = "Compressed bootstrap user data exceeds EC2 16 KiB limit."
    }
  }

  root_block_device {
    encrypted             = true
    volume_type           = "gp3"
    volume_size           = 20
    delete_on_termination = true

    tags = {
      Name = "ebs-eks-bootstrap"
    }
  }

  depends_on = [
    aws_eks_access_policy_association.bootstrap,
    aws_iam_role_policy.bootstrap,
    aws_iam_role_policy_attachment.bootstrap_ssm,
    aws_vpc_security_group_egress_rule.bootstrap,
    aws_vpc_security_group_ingress_rule.bootstrap_api,
    aws_s3_object.bootstrap_asset,
    module.eks,
    module.vpc
  ]

  tags = {
    Name = "ec2-eks-bootstrap"
  }
}

output "bootstrap_instance_id" {
  value = aws_instance.bootstrap.id
}

locals {
  bootstrap_files = toset(concat(tolist(fileset(path.module, "kubernetes/addons/*.yaml")), tolist(fileset(path.module, "monitoring/helm/*")), tolist(fileset(path.module, "monitoring/manifests/*.yaml")), tolist(fileset(path.module, "monitoring/alerts/*.yaml")), ["kubernetes/autoscaler/values.yaml", "scripts/install-autoscaler.sh", "scripts/test-node-scaling.sh", "kubernetes/namespace.yaml", "scripts/kubectl.sh", "scripts/helm.sh", "scripts/install-eks-addons.sh", "scripts/install-monitoring.sh", "scripts/uninstall-monitoring.sh", "scripts/prepare-destroy.sh", "scripts/verify-monitoring.sh", "scripts/verify-eks-context.sh", "scripts/aws-sdk.py"]))
  bootstrap_user_data = base64gzip(templatefile("${path.module}/terraform/bootstrap-eks.sh.tftpl", {
    region          = var.aws_region
    cluster         = module.eks.cluster_name
    vpc             = module.vpc.vpc_id
    alb_role        = module.eks_addons.alb_controller_role_arn
    bucket          = module.logging.bucket_name
    autoscaler_role = var.enable_cluster_autoscaler ? module.cluster_autoscaler[0].role_arn : ""
    assets          = { for p, object in aws_s3_object.bootstrap_asset : p => { key = object.key, sha256 = filesha256("${path.module}/${p}") } }
  }))
  bootstrap_user_data_size = length(local.bootstrap_user_data) * 3 / 4 - length(regexall("=", local.bootstrap_user_data))
}

output "bootstrap_user_data_size" {
  value = local.bootstrap_user_data_size
}

resource "aws_s3_object" "bootstrap_asset" {
  for_each               = local.bootstrap_files
  bucket                 = module.logging.bucket_name
  key                    = "bootstrap/${filesha256("${path.module}/${each.key}")}/${each.key}"
  source                 = "${path.module}/${each.key}"
  source_hash            = filesha256("${path.module}/${each.key}")
  server_side_encryption = "AES256"
}
