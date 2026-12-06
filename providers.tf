provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "end-to-end-cicd-pipeline-aws-eks"
      ManagedBy = "Terraform"
    }
  }
}
