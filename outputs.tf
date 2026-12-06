output "deployment_id" {
  value = random_id.deployment.hex
}

output "logs_bucket_name" {
  value = module.logging.bucket_name
}

output "logs_console_url" {
  value = "https://s3.console.aws.amazon.com/s3/buckets/${module.logging.bucket_name}?region=${var.aws_region}"
}

output "deployment_status" {
  value = "FOUNDATION_ONLY"
}
