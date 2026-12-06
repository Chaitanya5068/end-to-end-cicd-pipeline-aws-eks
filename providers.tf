provider "aws" {
  region              = var.aws_region
  allowed_account_ids = [var.expected_account_id]

  default_tags {
    tags = {
      Project   = "end-to-end-cicd-pipeline-aws-eks"
      ManagedBy = "Terraform"
    }
  }
}
