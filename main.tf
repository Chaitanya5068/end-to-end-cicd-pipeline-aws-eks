data "aws_caller_identity" "current" {}

resource "random_id" "deployment" {
  byte_length = 6
}

locals {
  name_prefix = "devops-${random_id.deployment.hex}"
}

# Foundation only: no core infrastructure until preflight is implemented.
resource "terraform_data" "foundation_guard" {
  lifecycle {
    precondition {
      condition     = !var.enable_infrastructure
      error_message = "Core infrastructure is not enabled in this development phase."
    }
  }
}

module "logging" {
  source = "./terraform/modules/logging"

  bucket_name    = "${local.name_prefix}-${data.aws_caller_identity.current.account_id}-logs"
  retention_days = var.log_retention_days

  depends_on = [terraform_data.foundation_guard]
}
