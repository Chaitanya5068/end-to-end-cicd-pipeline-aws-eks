provider "aws" {
  region              = var.aws_region
  access_key          = var.aws_access_key
  secret_key          = var.aws_secret_key
  allowed_account_ids = var.expected_account_id == null ? null : [var.expected_account_id]

  default_tags {
    tags = {
      Project     = "end-to-end-cicd-pipeline-aws-eks"
      ManagedBy   = "Terraform"
      Environment = "dev"
    }
  }
}
