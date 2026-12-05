variable "name_prefix" {
  description = "AWS resource naming prefix"
  type        = string
  default     = "devops"
}

variable "vpc_id" {
  description = "VPC ID for Jenkins"
  type        = string
}

variable "subnet_id" {
  description = "Public subnet ID for Jenkins"
  type        = string
}

variable "instance_type" {
  description = "Jenkins EC2 instance type"
  type        = string
  default     = "t3.large"
}

variable "root_volume_size" {
  description = "Root EBS volume size in GB"
  type        = number
  default     = 50
}

variable "iam_instance_profile_name" {
  description = "Jenkins IAM instance profile"
  type        = string
}

variable "scripts_directory" {
  description = "Directory containing installation scripts"
  type        = string
}
