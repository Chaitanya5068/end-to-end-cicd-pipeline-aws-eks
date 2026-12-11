output "instance_id" {
  description = "Jenkins EC2 instance ID"
  value       = aws_instance.jenkins.id
}

output "public_ip" {
  description = "Jenkins EC2 public IP"
  value       = aws_instance.jenkins.public_ip
}

output "private_ip" {
  description = "Jenkins EC2 private IP"
  value       = aws_instance.jenkins.private_ip
}

output "security_group_id" {
  description = "Jenkins security group ID"
  value       = aws_security_group.jenkins.id
}

output "ami_id" {
  description = "Ubuntu AMI ID"
  value       = aws_instance.jenkins.ami
}

output "user_data_size_bytes" {
  description = "Compressed EC2 user-data size in bytes"
  value       = local.user_data_size
}

output "instance_type" {
  description = "Jenkins instance type"
  value       = aws_instance.jenkins.instance_type
}

output "root_volume_id" {
  value = aws_instance.jenkins.root_block_device[0].volume_id
}
