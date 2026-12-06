output "state_bucket_name" {
  description = "S3 bucket used for Terraform remote state"
  value       = aws_s3_bucket.terraform_state.bucket
}

output "state_bucket_arn" {
  description = "Terraform state bucket ARN"
  value       = aws_s3_bucket.terraform_state.arn
}

output "aws_region" {
  description = "AWS deployment region"
  value       = var.aws_region
}

output "backend_config" {
  description = "Backend configuration for dev environment"

  value = {
    bucket              = aws_s3_bucket.terraform_state.bucket
    key                 = "dev/terraform.tfstate"
    region              = var.aws_region
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = [data.aws_caller_identity.current.account_id]
  }
}
