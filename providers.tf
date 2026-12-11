# BEGIN SOURCE: providers.tf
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
# END SOURCE: providers.tf

# BEGIN SOURCE: versions.tf
terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }
}
# END SOURCE: versions.tf
