variable "repository_name" {
  description = "Name of the ECR repository"
  type        = string
}

variable "image_retention_count" {
  description = "Number of tagged images to retain"
  type        = number
  default     = 10

  validation {
    condition = (
      var.image_retention_count >= 2 &&
      floor(var.image_retention_count) == var.image_retention_count
    )
    error_message = "Image retention must be an integer of at least 2."
  }
}

variable "untagged_image_retention_days" {
  description = "Retention period for untagged images"
  type        = number
  default     = 7

  validation {
    condition = (
      var.untagged_image_retention_days >= 1 &&
      floor(var.untagged_image_retention_days) == var.untagged_image_retention_days
    )
    error_message = "Retention days must be a positive integer."
  }
}

variable "force_delete" {
  description = "Allow deletion of a non-empty ECR repository"
  type        = bool
  default     = false
}